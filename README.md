# tanh(X) por Serie de Taylor en SystemVerilog — Arquitectura serie

Diseño e implementación en SystemVerilog de un circuito que calcula la tangente hiperbólica de una señal en punto fijo mediante su desarrollo en Serie de Taylor, con un único multiplicador y un único sumador reutilizados a lo largo de varios ciclos de reloj (arquitectura serie).

$$
\tanh(x) \approx x - \frac{x^3}{3} + \frac{2x^5}{15} - \frac{17x^7}{315} = x + a_3x^3 + a_5x^5 + a_7x^7
$$

## Contenido del repositorio

| Fichero | Descripción |
|---|---|
| `RTL/tanh_serie.sv` | Módulo del circuito: ruta de datos y unidad de control |
| `testbench/tanh_if.sv` | Interfaz `tanh_if`: señales, *modports*, señales internas observadas y aserciones A1–A3 |
| `testbench/tb_tanh.sv` | Módulo superior: instancia circuito, interfaz y test, y genera el reloj |
| `testbench/test.sv` | Programa de prueba: secuencia de los Test ID 01–09 |
| `testbench/tb_pkg.sv` | Paquete que incluye las clases del banco |
| `testbench/transaction.svh` | Clase `Transaction`: Test ID y código de entrada X (aleatorizable) |
| `testbench/driver.svh` | Clase `Driver`: aplica entradas y reset |
| `testbench/monitor.svh` | Clase `Monitor`: observa, compara con los modelos (scoreboard), cobertura e informe |
| `testbench/referencia_excel.dat` | 25 pares `X Y` (códigos enteros) del Excel del Lab 1 |
| `ejecutar.do` | Script de simulación para QuestaSim (fija la semilla aleatoria) |

## Interfaz

| Señal | Dir. | Ancho | Descripción |
|---|---|---|---|
| `Clk` | in | 1 | Reloj de sincronismo, 20 MHz (periodo 50 ns) |
| `ResetN` | in | 1 | Inicialización asíncrona, activa a nivel bajo |
| `X` | in | 16 | Dato de entrada, CA2, **Q2.14** (rango [-2, 2)) |
| `EnaData` | in | 1 | Indica que hay un dato nuevo; se atiende solo en `ESPERA` |
| `Y` | out | 16 | Resultado, CA2, **Q2.14** |
| `DataValid` | out | 1 | Pulso de un ciclo que indica que `Y` es válido |

## Formatos de punto fijo

Un número Qm.n es un entero en CA2 de m+n bits dividido entre 2ⁿ (m incluye el signo).

| Elemento | Formato | Bits | Rango / resolución |
|---|---|---|---|
| `X`, `X_reg` | Q2.14 | 16 | [-2, 2), 2⁻¹⁴ |
| `Aux_D`, `Temp` | **Q6.8** | 14 | [-32, 32), 2⁻⁸ |
| Coeficientes a₃, a₅, a₇ | Q1.7 | 8 | se amplían a Q2.14 para el multiplicador |
| Producto `Aux_D · factor` | Q8.22 | 30 | 6.8 × 2.14 |
| `Salida` (acumulador) e `Y` | Q2.14 | 16 | [-2, 2), 2⁻¹⁴ |
| Suma completa | Q7.14 | 21 | 6.14 + 6.14 con un bit de acarreo |

### Coeficientes (Q1.7: entero almacenado / 128)

| Coeficiente | Valor exacto | Entero | Valor en Q1.7 |
|---|---|---|---|
| a₃ | −1/3 ≈ −0,3333 | −43 | −0,3359 |
| a₅ | 2/15 ≈ 0,1333 | 17 | 0,1328 |
| a₇ | −17/315 ≈ −0,0540 | −7 | −0,0547 |

En el multiplicador se ponen en Q2.14 añadiendo un bit de signo a la izquierda y 7 ceros a la derecha (`{A[7], A, 7'b0}`), sin cambiar su valor.

### Conversiones entre formatos

Todas las conversiones son cableado combinacional; los registros guardan y sacan siempre el mismo número de bits.

| Conversión | Código | Qué se hace | ¿Pierde información? |
|---|---|---|---|
| X: Q2.14 → Q6.8 | `{{4{X_reg[15]}}, X_reg[15:6]}` | 4 copias del signo a la izquierda; se quitan 6 bits fraccionarios | Sí: truncado hacia −∞ |
| Producto: Q8.22 → Q6.8 | `producto[27:14]` | Se quitan 14 bits fraccionarios y 2 enteros | Sí: truncado (los enteros sobrantes caben en el rango usado) |
| `Aux_D`: Q6.8 → Q6.14 | `{Aux_D, 6'b0}` | 6 ceros a la derecha | No |
| `Salida`: Q2.14 → Q6.14 | `{{4{Salida[15]}}, Salida}` | 4 copias del signo a la izquierda | No |
| Suma: Q7.14 → Q2.14 | `suma[15:0]` | Se quitan 5 bits enteros | Solo si el resultado no cabe (no hay saturación) |

El monitor comprueba en cada ciclo que `Aux_D` cabe en Q6.8 y que cada suma almacenada cabe en Q2.14.

## Arquitectura

![Arquitectura serie](docs/arquitectura_serie.png)

La ruta de datos se compone de:

- **Registro de entrada `X_reg`** (Q2.14), que captura X cuando llega `EnaData` en `ESPERA`.
- **Multiplicador**, con un operando en `Aux_D` y el otro seleccionado por `Sel_1` (X o un coeficiente) y `Sel_2` (1, a₃, a₅, a₇).
- **Cadena de multiplexores Load → Start** que decide qué se carga en `Aux_D`: `Temp`, X convertido a Q6.8 o el producto truncado a Q6.8.
- **Registro `Temp`** (Q6.8), que guarda la potencia x²ᵏ⁺¹ mientras se multiplica por su coeficiente.
- **Sumador y acumulador `Salida`** (Q2.14), que van sumando los términos de la serie alineados en Q6.14.

### Señales de control

| Señal | 0 | 1 |
|---|---|---|
| `Start` | selecciona X (Q6.8) | selecciona el producto |
| `Load` | selecciona `Temp` | selecciona la salida del mux `Start` |
| `Ena_1` | **carga** `Aux_D` | `Aux_D` conserva su valor |
| `Ena_2` | **carga** `Salida ← Salida + Aux_D` | `Salida` conserva su valor |
| `Load_Temp` | `Temp` conserva su valor | `Temp ← Aux_D` |
| `Sel_1` | selecciona X | selecciona el coeficiente |
| `Sel_2` | `00` → 1, `01` → a₃, `10` → a₅, `11` → a₇ | |

`Ena_1` y `Ena_2` son activas a nivel bajo. `Load` tiene prioridad sobre `Start`.

## Funcionamiento

Un cálculo ocupa **14 ciclos de reloj**: el flanco de captura y 13 de cálculo. `DataValid` se activa tras el flanco 13 posterior a la captura, y la siguiente muestra puede capturarse en el flanco siguiente (capturas separadas 14 periodos).

| Ciclo | Operación | Aux_D | Temp | Salida |
|---|---|---|---|---|
| 0 | ESPERA + `EnaData`: captura X y pone a cero los registros | 0 | 0 | 0 |
| 1 | Carga X en Q6.8 | X | 0 | 0 |
| 2 | Calcula X² y suma el primer término | X² | 0 | X |
| 3 | Calcula X³ | X³ | 0 | X |
| 4 | Multiplica por a₃ y guarda X³ en Temp | a₃X³ | X³ | X |
| 5 | Suma a₃X³ y recupera X³ de Temp | X³ | X³ | X + a₃X³ |
| 6 | Calcula X⁴ | X⁴ | X³ | ″ |
| 7 | Calcula X⁵ | X⁵ | X³ | ″ |
| 8 | Multiplica por a₅ y guarda X⁵ en Temp | a₅X⁵ | X⁵ | ″ |
| 9 | Suma a₅X⁵ y recupera X⁵ de Temp | X⁵ | X⁵ | … + a₅X⁵ |
| 10 | Calcula X⁶ | X⁶ | X⁵ | ″ |
| 11 | Calcula X⁷ | X⁷ | X⁵ | ″ |
| 12 | Multiplica por a₇ y guarda X⁷ en Temp | a₇X⁷ | X⁷ | ″ |
| 13 | Suma a₇X⁷, registra `Y` y activa `DataValid` | X | X⁷ | … + a₇X⁷ |

### Unidad de control

La máquina de estados tiene **14 estados**: `ESPERA` y `CICLO_1` … `CICLO_13`, uno por ciclo del cronograma de la sesión 2.

- Las salidas de control tienen valores por defecto (`Start=1`, `Load=1`, `Ena_1=0`, `Ena_2=1`, `Sel_1=0`, `Sel_2=00`, `Load_Temp=0`) y cada estado cambia solo las que necesita.
- En `ESPERA` (`Ena_1=1`) el circuito aguarda `EnaData`. En el flanco de captura guarda X, pone a cero `Aux_D`, `Temp` y `Salida` y pasa a `CICLO_1`.
- En `CICLO_13` se registra `Y`, se activa `DataValid` durante un ciclo y se vuelve a `ESPERA`.
- `ResetN = 0` lleva el circuito a `ESPERA` y pone a cero todos los registros desde cualquier estado.
- Si llega un `EnaData` mientras se está calculando, se ignora.
- Un estado no válido vuelve a `ESPERA`.

## Banco de pruebas

Estructura en clases: `Transaction` → `Driver` (aplica entradas) y `Monitor` (observa una vez por flanco, 1 ns después, y hace de scoreboard). El banco observa además las señales internas del circuito (`Estado`, `Control`, `X_reg`, `Aux_D`, `Temp`, `Salida`) mediante `assign` jerárquicos en `tb_tanh.sv`, sin cambiar los puertos del módulo sintetizable.

### Modelos de referencia

- **`referencia(q)`**: modelo entero bit a bit del circuito (mismos truncados Q6.8). Se exige coincidencia exacta con `Y` en todas las muestras.
- **`referencia_excel(q)`**: reproduce las fórmulas del Excel (X sin truncar y potencias cuantificadas directamente).
- **tanh ideal** en `real`, para medir el error relativo. Se exige < 5 % en ID01 y, en ID03, dentro del intervalo de trabajo ±17157 (≈ ±π/3).

### Comprobaciones en cada ciclo

Estado y transición, las 8 señales de control frente a la tabla del Lab 2, el contenido de `X_reg`, `Aux_D`, `Temp` y `Salida`, que no haya desbordamientos, la latencia de 13 ciclos y que `Y` no cambie sin `DataValid`.

### Aserciones (`tanh_if.sv`)

| Aserción | Comprueba |
|---|---|
| A1 | `DataValid` dura un único ciclo |
| A2 | `Y` solo cambia con `DataValid` |
| A3 | No hay resultado sin una captura previa |

### Test ID

| ID | Prueba | Resultados esperados |
|---|---|---|
| 01 | Barrido de −π/2 a +π/2 cada 0,1 (incluidos ±25735) y coincidencia exacta con el Excel | 33 |
| 02 | `X` cambia con `EnaData=0`: `Y` se conserva y no hay resultado | 2 |
| 03 | Signos, cero, vecinos de los saltos de truncado a Q6.8, bordes ±17157/±17158 y las 25 filas del Excel (tolerancia 1 LSB) | 50 |
| 04 | `EnaData` durante el cálculo (ciclos 1, 6 y 12) no sustituye la muestra | 3 |
| 05 | Reset durante el cálculo (ciclos 1, 6, 12) y durante `DataValid`, con recuperación | 5 |
| 06 | Cuatro capturas seguidas separadas exactamente 14 periodos | 4 |
| 07 | Reset asíncrono inicial aplicado entre flancos | 0 |
| 08 | 100 entradas aleatorias en [−25735, 25735] | 100 |
| 09 | Simetría para ±0,125, ±0,25, ±0,5, ±0,75 y ±1 | 10 |

Cobertura funcional: `cg_entradas` (11 regiones del intervalo de entrada) y `cg_protocolo` (7 situaciones del protocolo).

### Ficheros generados

- `resultados_tests.csv`: estado, comprobaciones y fallos (implementación / precisión / Excel) por Test ID, y estado de las aserciones.
- `resultados_muestras.csv`: por muestra, `X`, `Y`, modelo serie, modelo Excel y error relativo.

## Simulación

### Vivado (XSim)

1. Añadir los ficheros de `RTL/` y `testbench/` como fuentes de simulación, con `tb_top` como módulo superior.
2. Copiar `referencia_excel.dat` a `<proyecto>.sim/sim_1/behav/xsim/` o añadirlo al proyecto como fichero de simulación; si no, el ID03 termina con `$fatal`.
3. Pulsar *Run Simulation*.
4. Por defecto Vivado solo muestra el reloj y solo simula 1 µs. Para ver todas las ondas y simular hasta el final, ejecutar en la consola Tcl:

   ```tcl
   restart
   add_wave /tb_top/vif
   add_wave /tb_top/dut
   run all
   ```

   - `add_wave /tb_top/vif` añade las entradas y salidas del circuito (`Clk`, `ResetN`, `X`, `EnaData`, `Y`, `DataValid`).
   - `add_wave /tb_top/dut` añade los registros y las señales de control internas.
   - Las señales deben añadirse **antes** de `run all`; si se añaden después, aparecen sin valores.




## Resultados (Vivado 2025.2, 30/11/2026)

La simulación termina con `$finish` a 138 025 ns. **Todos los tests pasan: 0 errores y 0 aserciones fallidas.**

| Test | Prueba | Comprobaciones | Errores | Aserciones | Resultado |
|---|---|---|---|---|---|
| 01 | Precisión en [−π/2, π/2] (pasos de 0,1 rad) frente a Excel | 121 | 0 | 0 | PASA |
| 02 | `EnaData` controla la lectura de un nuevo valor | 9 | 0 | 0 | PASA |
| 03 | Aritmética: casos dirigidos y 25 muestras del Excel | 197 | 0 | 0 | PASA |
| 04 | Muestra capturada y peticiones durante la ocupación | 21 | 0 | 0 | PASA |
| 05 | Reset durante el cálculo y recuperación | 24 | 0 | 0 | PASA |
| 06 | Latencia y ritmo máximo (capturas cada 14 ciclos) | 24 | 0 | 0 | PASA |
| 07 | Reset inicial asíncrono | 1 | 0 | 0 | PASA |
| 08 | 100 transacciones aleatorias en [−π/2, π/2] (semilla 2026) | 344 | 0 | 0 | PASA |
| **Total** | | **741** | **0** | **0** | **PASA** |

### Precisión

El error relativo se mide frente a la tanh ideal. Se exige < 5 % dentro del rango de trabajo, ±60° (±π/3 ≈ ±1,047 rad).

| Test | Resultados | Máx. \|Y − Excel\| (códigos Q2.14) | Error máx. en el rango de trabajo | Fuera del rango |
|---|---|---|---|---|
| 01 | 33 | 128 | 3,821 % | máx. 73,12 %, 11 muestras ≥ 5 % |
| 03 | 36 | 64 | 4,395 % | — |
| 08 | 100 | 128 | 3,812 % | máx. 70,77 %, 55 muestras ≥ 5 % |

- **Dentro de ±60° el error nunca llega al 5 %.** El peor caso es 4,395 %, en el test 03.
- **Fuera de ±60° el error crece rápidamente:** 6,5 % en x = 1,13 rad y 73,1 % en ±π/2, donde el circuito da ≈ 0,25 frente a 0,917. Es una limitación matemática de la serie truncada en x⁷, no del hardware, y por eso esas muestras se informan pero no cuentan como error.
- **Diferencias con el Excel:** son siempre múltiplos de 64 códigos Q2.14, es decir, de 1 o 2 pasos de 2⁻⁸ (la resolución de Q6.8). El Excel cuantifica cada potencia directamente, mientras que el circuito trunca después de cada producto intermedio, y eso puede desplazar un paso cada término.

### Protocolo

- **Test 04:** las tres peticiones con `EnaData` durante el cálculo (ciclos 1, 6 y 12, con X = −8192) se ignoran y no sustituyen la muestra capturada.
- **Test 05:** el reset entre flancos en los ciclos 1, 6 y 12 cancela la operación en curso (X = 12000) y el circuito se recupera correctamente.
- **Monitor:** 184 capturas, 181 resultados, 3 peticiones ignoradas y 3 operaciones canceladas. Las 3 capturas sin resultado son justo las canceladas por reset.

### Cobertura funcional

| Grupo | Qué mide | Cobertura |
|---|---|---|
| `cg_entrada` | Regiones de X, signo e Y | 100 % |
| `cg_ocupado` | Peticiones ignoradas durante el cálculo | 75 % |
| `cg_reset_ritmo` | Fase del cálculo en la que llega el reset | 80 % |
| `cg_separacion` | Ritmo de capturas | 100 % |

`cg_ocupado` y `cg_reset_ritmo` no llegan al 100 % porque los tests 04 y 05 solo prueban tres fases del cálculo (ciclos 1, 6 y 12). Para cerrarlos habría que añadir las fases que faltan en esos grupos.