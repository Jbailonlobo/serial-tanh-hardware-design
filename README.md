# tanh(X) por Serie de Taylor en SystemVerilog — Arquitectura serie

Diseño e implementación en SystemVerilog de un circuito que calcula la tangente hiperbólica de una señal en punto fijo mediante su desarrollo en Serie de Taylor, con un único multiplicador y un único sumador reutilizados a lo largo de varios ciclos de reloj (arquitectura serie).

$$
\tanh(x) \approx x - \frac{x^3}{3} + \frac{2x^5}{15} - \frac{17x^7}{315} = x + a_3x^3 + a_5x^5 + a_7x^7
$$

## Contenido del repositorio

| Fichero | Descripción |
|---|---|
| `tanh_serie.sv` | Módulo del circuito: ruta de datos  y unidad de control |
| `tb_tanh.sv` | Banco de pruebas con la interfaz `tanh_if`, modelo de referencia y aserciones |

## Interfaz

| Señal | Dir. | Ancho | Descripción |
|---|---|---|---|
| `Clk` | in | 1 | Reloj de sincronismo, 20 MHz |
| `ResetN` | in | 1 | Inicialización asíncrona, activa a nivel bajo |
| `X` | in | 16 | Dato de entrada, CA2, **Q2.14** (rango [-2, 2)) |
| `EnaData` | in | 1 | Pulso de un ciclo que indica que hay un dato nuevo |
| `Y` | out | 16 | Resultado, CA2, **Q3.13** |
| `DataValid` | out | 1 | Pulso de un ciclo que indica que `Y` es válido |

### Formatos de punto fijo

- **Entrada X — Q2.14:** 2 bits de parte entera (incluido el signo), según el enunciado.
- **Salida Y — Q3.13:** con 4 términos y X en [-2, 2), el polinomio alcanza |p(x)| ≈ 3,31, por lo que se necesitan signo + 2 bits enteros. La salida satura si se sale de rango.
- **Formato interno — Q10.22 (32 bits):** usado en `Aux_D`, `Temp`, `Salida` y los coeficientes; admite potencias de hasta x⁹ (|x⁷| < 128).

## Arquitectura

![Arquitectura serie](docs/arquitectura_serie.png)


La ruta de datos se compone de:

- **Registro de entrada `X_reg`**, que captura X cuando llega `EnaData`.
- **Multiplicador**, con un operando en `Aux_D` y el otro seleccionado por `Sel_1` (X o un coeficiente) y `Sel_2` (1, a₃, a₅, a₇).
- **Cadena de multiplexores Start → Load → Ena_1** que decide qué se carga en `Aux_D`.
- **Registro `Temp`**, que guarda la potencia x²ᵏ⁺¹ mientras se multiplica por su coeficiente.
- **Sumador y acumulador `Salida`**, que van sumando los términos de la serie.

### Señales de control

| Señal | 0 | 1 |
|---|---|---|
| `Start` | selecciona `X_reg` | selecciona el producto |
| `Load` | selecciona `Temp` | selecciona la salida del mux `Start` |
| `Ena_1` | **carga** `Aux_D` | `Aux_D` conserva su valor |
| `Ena_2` | **carga** `Salida ← Salida + Aux_D` | `Salida` conserva su valor |
| `Load_Temp` | `Temp` conserva su valor | `Temp ← Aux_D` |
| `Sel_1` | selecciona X | selecciona el coeficiente |
| `Sel_2` | `00` → 1, `01` → a₃, `10` → a₅, `11` → a₇ | |

`Ena_1` y `Ena_2` son activas a nivel bajo.

## Funcionamiento

El cálculo dura **14 ciclos de reloj**: un ciclo de captura y 13 de cálculo. `DataValid` se activa en el flanco 13 tras la captura.

| Ciclo | Operación | Aux_D | Temp | Salida |
|---|---|---|---|---|
| 0 | ESPERA + `EnaData`: captura X y pone a cero los registros | 0 | 0 | 0 |
| 1 | Carga X | X | 0 | 0 |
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

La máquina de estados tiene dos estados, `ESPERA` y `CALCULO`, y un contador `ciclo` (1 … 13):

- En `ESPERA` el circuito aguarda `EnaData`. En el flanco de captura guarda X, pone a cero `Aux_D`, `Temp` y `Salida` y pasa a `CALCULO`.
- En `CALCULO` las señales de control se decodifican a partir del contador. Los ciclos 1–3 tienen una lógica propia y, desde el ciclo 4, se repite un patrón de 4 ciclos por término: coeficiente → suma → ·X → ·X.
- En el último ciclo se registra `Y`, se activa `DataValid` y se vuelve a `ESPERA`.
- `ResetN = 0` lleva el circuito a `ESPERA` desde cualquier estado.
- Si llega un `EnaData` mientras se está calculando, se ignora.

## Parámetros

| Parámetro | Por defecto | Descripción |
|---|---|---|
| `N_TERMS` | 4 | Número de términos de la serie (≥ 2) |
| `W` | 32 | Ancho de los registros internos |
| `FW` | 22 | Bits fraccionarios internos |
| `YI` | 3 | Bits de parte entera de `Y` (incluido el signo) |

La latencia general es **4·N_TERMS − 3** ciclos de cálculo tras la captura. Si se cambia el número de términos, hay que revisar `YI` (el rango del polinomio crece: ~7,9 con 5 términos) y `W`/`FW` (para 6 términos x¹¹ llega a 2048).

## Banco de pruebas

`tb_tanh.sv` incluye:

- **Interfaz `tanh_if`** con *clocking block* y *modports* `dut`/`tb`.
- **Casos dirigidos:** 0, ±0,5, ±1, ±1 LSB y los extremos del rango.
- **Barrido** de todo el rango de X y **500 valores aleatorios**.
- **Reset asíncrono** en mitad de un cálculo.
- **Modelo de referencia:** el polinomio de Taylor calculado en `real`, con una tolerancia de 4 LSB. También informa del error frente a `$tanh` para |x| < 1,5.
- **Comprobaciones:** latencia exacta de 13 ciclos y aserción de que `DataValid` dura un único ciclo.

