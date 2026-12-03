// Una transacción reúne la información de una operación. Se debe crear una instancia nueva con new() para cada captura.
// Así, el mailbox recibe objetos diferentes y una captura nueva no modifica los datos de una transacción anterior.
// Esta clase define el objeto, pero crear uno nuevo por captura es responsabilidad del código que la utiliza.
class transaction;

  // Dato de entrada: número de 16 bits con signo. Al ser signed, puede representar valores positivos y negativos. "rand" permite generar un valor 
  // aleatorio para x cuando se llama a randomize() sobre el objeto. Declararlo rand no lo aleatoriza automáticamente.
  rand logic signed [15:0] x;

  // Dato de salida: también tiene 16 bits y signo. No es rand porque se utiliza para guardar el resultado obtenido del circuito.
  logic signed [15:0] y;

  // Identificador del test al que pertenece esta transacción. Permite relacionar los datos y resultados con su prueba.
  int test_id;

  // ciclo_captura: guarda el ciclo en el que se captura la entrada y latencia: guarda los ciclos que tarda en obtenerse el resultado.
  int ciclo_captura, latencia;

  // Etiqueta con el ángulo nominal asociado al caso de prueba.
  int etiqueta_grados;


  // Restricción para la generación aleatoria de x. Cuando se llama a randomize(), x debe quedar dentro del intervalo [X_MIN, X_MAX], 
  // incluyendo ambos extremos. int'(x) convierte x a un entero de 32 bits.
  // Esta restricción actúa durante randomize(); no impide que otra parte del código asigne directamente otro valor a x.
  constraint dominio {
    int'(x) inside {[X_MIN:X_MAX]};
  }


  // Constructor de la clase. Se ejecuta al crear una instancia mediante new().
  function new();

    // Inicialmente, la transacción no tiene un ángulo indicado, esto lo señalamos dandole el valor 999.
    etiqueta_grados = 999;

  endfunction


  // Devuelve la entrada x expresada como número real. x se interpreta en punto fijo con 14 bits fraccionarios: el entero almacenado representa 
  // el valor real multiplicado por 2^14 = 16384. Por tanto al dividir por 16384.0, elimina la escala del formato de punto fijo.
  function real x_real();

    return real'($signed(x)) / 16384.0;

  endfunction


  // Devuelve la salida y expresada como número real. Aplica la misma conversión de punto fijo que x_real().
  function real y_real();

    return real'($signed(y)) / 16384.0;

  endfunction


  // Muestra un resumen de la transacción en la consola del simulador. Sirve para consultar la entrada, la salida y la latencia.
  function void mostrar();

    // Muestra el identificador con un mínimo de dos cifras, rellenando con un cero a la izquierda si hace falta.
    // Tambien muestra el valor de entrada y de salida en decimal. X e Y se imprimen como enteros almacenados en punto fijo.
    $display("[TR][TEST %02d] X=%0d Y=%0d latencia=%0d",
             test_id, x, y, latencia);

  endfunction

endclass