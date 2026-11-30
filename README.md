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

### QuestaSim

Ejecutar `ejecutar.do` desde la carpeta de la práctica (allí está `referencia_excel.dat` y se fija la semilla del ID08).

### Vivado (XSim)

1. Añadir los ficheros de `RTL/` y `testbench/` como fuentes de simulación, con `tb_tanh` como módulo superior.
2. Copiar `referencia_excel.dat` a `<proyecto>.sim/sim_1/behav/xsim/` o añadirlo al proyecto como fichero de simulación; si no, el ID03 termina con `$fatal`.
3. *Run Simulation* y después `run all` en la consola Tcl (por defecto Vivado solo simula 1 µs). La simulación se detiene en el `$stop` final, a unos 162 µs.

## Resultados (Vivado 2025.2, 30/11/2026)

| ID | Estado | Comprobaciones | Fallos | Implementación | Precisión | Excel |
|---|---|---|---|---|---|---|
| 01 | FALLA | 5314 | 46 | 0 | 13 | 33 |
| 02 | PASA | 415 | 0 | 0 | 0 | 0 |
| 03 | FALLA | 8051 | 31 | 0 | 8 | 23 |
| 04 | PASA | 673 | 0 | 0 | 0 | 0 |
| 05 | PASA | 1315 | 0 | 0 | 0 | 0 |
| 06 | PASA | 626 | 0 | 0 | 0 | 0 |
| 07 | PASA | 3 | 0 | 0 | 0 | 0 |
| 08 | PASA | 15901 | 0 | 0 | 0 | 0 |
| 09 | PASA | 1597 | 0 | 0 | 0 | 0 |

- **Aserciones fallidas: 0.** Cobertura de entradas y de protocolo: **100 %**.
- **Ningún fallo de implementación:** el circuito coincide bit a bit con su modelo en todos los ciclos y todas las muestras.

### Interpretación de los fallos

1. **Precisión cerca de cero (8 fallos en ID03).** Al pasar X a Q6.8 se pierden 6 bits, así que el término X solo vale múltiplos de 64 LSB y los negativos se truncan hacia −∞. Con X = −1 se obtiene Y = −64 (error relativo del 6300 %, el máximo informado); con X = 1, 2 o 63, Y = 0 (100 %). En valor absoluto son pocos LSB.
2. **Precisión en los extremos (13 fallos en ID01).** Para |x| > ~1,1 la serie truncada en x⁷ deja de aproximar tanh: en ±π/2 da ≈ 0,25 frente a 0,92 (≈ 73 %). Es una limitación matemática de la serie, no del hardware. El ID01 exige el 5 % en todo [−π/2, π/2], mientras que el ID03 solo dentro de ±π/3.
3. **Diferencias con el Excel (33 fallos en ID01 y 23 en ID03).** El Excel conserva X completo y calcula las potencias directamente; el circuito trunca X a Q6.8 y cada producto intermedio. Las diferencias van de 1 a 67 LSB. El modelo `referencia_excel` coincide con las 25 filas del `.dat`, por lo que la discrepancia es de método, no de lectura.

Para que estas comprobaciones pasen habría que limitar la exigencia del 5 % al intervalo de trabajo y comparar con un Excel que reproduzca los truncados Q6.8 (o relajar la tolerancia).