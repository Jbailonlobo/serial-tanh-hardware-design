// 1 ns es la unidad de tiempo: un #1 sin unidad significa esperar 1 ns.
// 1 ps es la precision con la que el simulador representa esos tiempos.
`timescale 1ns/1ps

// Agrupamos las declaraciones comunes del banco de pruebas: constantes, funciones, tipos y clases relacionadas.
// Un fichero por clase y un package para reunir las clases relacionadas.

package tanh_pkg;

  // Numero de pruebas del banco. Los identificadores van de 1 a 9. Usamos esta constante al dimensionar los contadores
  // y al recorrer el informe para que los Test 08 y 09 tengan sus propios resultados, igual que los anteriores.
  localparam int N_TESTS = 9;

  // Numero de bits fraccionarios de los registros Aux_D y Temp. Con 6 bits enteros, incluido el signo, FRAC_AUX=8 da Q6.8:14 bits totales y una resolucion de 2^-8.
  // El top pasa este valor al DUT y el modelo del scoreboard lo utiliza para reproducir la misma precision aritmetica.
  parameter int FRAC_AUX = 8;

  // Periodos de reloj desde la captura de X hasta la publicacion del resultado con DataValid=1.
  // Corresponde a los 13 ciclos de calculo de nuestra arquitectura. El monitor y las aserciones comprueban este tiempo.
  parameter int LATENCIA = 13;

  // El enunciado especifica un reloj de 20 MHz: T = 1/f = 50 ns. El top cambia Clk cada T/2 = 25 ns. Usamos time porque el parametro representa una duracion.
  parameter time PERIODO = 50ns;    // 20 MHz

  // Constante real para convertir los angulos del barrido: radianes = grados * PI / 180.
  parameter real PI = 3.141592653589793;

  // Umbral de error relativo de los Test 01 y 09: |Y_DUT - tanh(x)| / |tanh(x)| < 0.05, es decir, menor del 5 %.
  // En x=0 se comprueba Y=0 por separado para evitar dividir entre cero. En el Test 08 medimos el error exterior,
  // pero superar este umbral no hace fallar esa prueba porque sus entradas estan fuera del rango de trabajo.
  parameter real LIMITE_ERROR = 0.05;

  // Numero de entradas aleatorias del Test 03 por defecto. Complementan el barrido y las entradas dirigidas.
  parameter int N_ALEATORIAS = 100;

  // Numero de entradas aleatorias del Test 09 por defecto. Se generan dentro del rango de trabajo de +/-60 grados.
  // Esta cantidad es independiente de las 100 aleatorias del Test 03. +N_RANDOM_PRECISION permite cambiarla al simular.
  parameter int N_ALEATORIAS_PRECISION = 1000;

  // Semilla del generador de entradas aleatorias. Mantenerla permite repetir la secuencia en las mismas condiciones de simulacion y reproducir un fallo para depurarlo.
  parameter int SEMILLA = 2026;

  // Semilla propia del Test 09. Su secuencia no depende de cuantas entradas aleatorias se hayan generado en el Test 03.
  parameter int SEMILLA_PRECISION = 2027;

  // Intervalo angular elegido para el barrido de trabajo.
  // Los grados se convierten a radianes antes de codificarlos.
  localparam int GRADOS_MIN = -60;
  localparam int GRADOS_MAX = 60;

  // Separacion entre los angulos del barrido:-60, -58, -56, ..., 58, 60 grados.
  localparam int PASO_GRADOS = 2;

  // Numero de muestras incluyendo ambos extremos: (60 - (-60))/2 + 1 = 61.
  // Lo calculamos a partir del intervalo y del paso para mantener coherente el recuento esperado si modificamos el barrido.
  localparam int N_MUESTRAS_PRECISION = (GRADOS_MAX-GRADOS_MIN)/PASO_GRADOS + 1;

  // Limites angulares del dominio general. El Test 08 recorre desde -90 hasta -62 y desde +62 hasta +90, cada 2 grados.
  // Los valores en grados solo preparan el estimulo. La referencia matematica utiliza el X realmente cuantificado a Q2.14.
  localparam int GRADOS_DOMINIO_MIN = -90;
  localparam int GRADOS_DOMINIO_MAX = 90;

  // Hay 15 angulos a cada lado y dos codigos adicionales justo fuera de +/-60 grados: 15 + 15 + 2 = 32 entradas.
  localparam int N_MUESTRAS_EXTERIOR = (GRADOS_MIN-GRADOS_DOMINIO_MIN)/PASO_GRADOS + (GRADOS_DOMINIO_MAX-GRADOS_MAX)/PASO_GRADOS + 2;

  // Limites del dominio general [-PI/2, +PI/2], codificados en Q2.14. Con 14 bits fraccionarios: codigo = floor(x * 2^14).
  // La restriccion de transaction usa estos limites para generar X.
  localparam int X_MIN = -25736;    // floor(-pi/2 * 16384)
  localparam int X_MAX = 25735;

  // Limites codificados del intervalo de trabajo [-60, +60] grados. Se aplica la misma conversion a radianes y cuantificacion:
  // floor((grados * PI / 180) * 16384). El scoreboard los usa para clasificar las entradas como interiores o exteriores al intervalo de trabajo.
  localparam int TRABAJO_MIN = -17158;
  localparam int TRABAJO_MAX = 17157;

  // Vectores del Excel ORIGINAL: hoja Truncar resultados parciales 8 ,
  // A16:A40, D16:D40 y T16:T40. No proceden del modelo del DUT.
  localparam int N_VECTORES_EXCEL = 25;
  localparam int EXCEL_GRADOS[N_VECTORES_EXCEL] = '{
    -60, -55, -50, -45, -40, -35, -30, -25, -20, -15, -10, -5, 0,
    5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60
  };
  localparam int EXCEL_X[N_VECTORES_EXCEL] = '{
    -17158, -15728, -14298, -12868, -11439, -10009, -8579, -7149,
    -5720, -4290, -2860, -1430, 0, 1429, 2859, 4289, 5719, 7148,
    8578, 10008, 11438, 12867, 14297, 15727, 17157
  };
  localparam int EXCEL_Y[N_VECTORES_EXCEL] = '{
    -12358, -12016, -11482, -10820, -9903, -8985, -7939, -6765,
    -5592, -4290, -2924, -1494, 0, 1429, 2795, 4161, 5463, 6636,
    7746, 8792, 9710, 10627, 11289, 11887, 12229
  };

// Devuelve el nombre de la prueba a partir de su identificador. Centralizamos los nombres para utilizarlos en los informes sin
// repetir los textos en distintos lugares del banco. Automatic hace que cada llamada tenga sus propios argumentos y variables locales, sin compartirlos con otras llamadas.
function automatic string descripcion_test(int id);

  // Seleccionamos el texto correspondiente al identificador recibido.
  case (id)
    1: return "Precision -60 a +60 grados (paso 2)";
    2: return "Igualdad exacta con las 25 muestras del Excel";
    3: return "Aritmetica y caracterizacion de entradas dirigidas/aleatorias";
    4: return "EnaData controla la captura";
    5: return "Entrada capturada y peticiones durante ocupacion";
    6: return "Latencia 13 y capturas cada 14 periodos";
    7: return "Reset asincrono inicial y durante el calculo";
    8: return "Caracterizacion dirigida fuera del rango de trabajo";
    9: return "Precision con entradas aleatorias dentro de +/-60 grados";

    // Contemplamos identificadores distintos de los nueve definidos.
    default: return "Test desconocido";
  endcase
endfunction

// Reunimos los contadores y las funciones de informe en una clase. Sus miembros son static para mantener un registro comun a todo
// el banco y poder acceder a ellos sin crear un objeto informe.
class informe;

  // Arrays de nueve contadores, indexados por el identificador del test. Pruebas cuenta comprobaciones realizadas, no ejecuciones completas
  // de cada test. Y errores cuenta las comprobaciones que han fallado.
  static int pruebas [1:N_TESTS] = '{default:0};
  static int errores [1:N_TESTS] = '{default:0};

  // Registra una comprobacion: id identifica el test al que pertenece. Pasa vale 1 si se cumple la condicion y 0 si falla.
  // Mensaje explica el fallo. Y usar_error selecciona como comunicarlo, si se omite, vale 1.
  static function void comprobar(
    int id, bit pasa, string mensaje, bit usar_error = 1
  );

    // Contamos la comprobacion tanto si pasa como si falla.
    pruebas[id]++;

    // !pasa significa que la condicion comprobada no se cumple.
    if (!pasa) begin
      errores[id]++;

      // $error comunica el fallo al simulador con severidad de error y $display solo imprime el mensaje.
      // La segunda opcion permite registrar fallos sin emitir $error, para completar el informe cuando interese continuar las pruebas.
      // En ambos casos el fallo ya queda contado en errores[id].
      if (usar_error) $error("[TEST %02d] %s", id, mensaje);
      else $display("[TEST %02d][FALLO] %s", id, mensaje);
    end
  endfunction

  // Imprime la cabecera que permite reconocer el comienzo de una prueba.
  static function void iniciar(int id, string nombre);
    $display("\n[TEST %02d] %s", id, nombre);
  endfunction
endclass


// Convierte un valor real en radianes al codigo entero de entrada Q2.14. Multiplicamos por 2^14 = 16384 porque hay 14 bits fraccionarios.
// $floor redondea hacia menos infinito. $rtoi convierte ese resultado, que sigue siendo de tipo real,a un entero.
function automatic int codigo(real radianes);
  return $rtoi($floor(radianes * 16384.0));
endfunction


// Prepara una entrada X a partir de un angulo indicado en grados. Se usa en los barridos y en otras pruebas expresadas en grados.
// Devuelve el codigo de 16 bits, el driver se encarga de enviarlo.
function automatic logic signed [15:0] codigo_grados(int grados);
  real radianes;
  int codigo_entero;

  // Pasamos de grados a radianes.
  radianes = real'(grados) * PI / 180.0;

  // Pasamos de radianes al entero que los representa en Q2.14.
  codigo_entero = codigo(radianes);

  // Devolvemos ese entero expresado en 16 bits.
  return 16'(codigo_entero);
endfunction


// Definimos accion_t como un tipo enumerado para identificar las acciones que observa el monitor y registrar su cobertura. Usar nombres permite entender el 
// significado de cada valor: CAPTURA: se acepta una entrada. IGNORADA: una peticion llega mientras el circuito esta ocupado. RESULTADO: se publica una salida.
// REINICIO: se activa el reset.
typedef enum int {CAPTURA, IGNORADA, RESULTADO, REINICIO} accion_t;


// Mantenemos un fichero por clase, y las agrupamos porque colaboran en el mismo banco de pruebas.
// El orden permite declarar los tipos antes de utilizarlos: las otras clases utilizan transaction y monitor utiliza scoreboard.
`include "transaction.svh"
`include "driver.svh"
`include "scoreboard.svh"
`include "monitor.svh"

endpackage
