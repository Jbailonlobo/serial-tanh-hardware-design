// El driver es el componente del entorno de pruebas encargado de aplicar estímulos al DUT.
// En este caso controla: X: dato de entrada, EnaData: señal que habilita la captura del dato y ResetN: reset activo a nivel bajo.
// También controla cuándo se aplican los estímulos y cuánto se espera. Las comprobaciones de los resultados se realizan en el test o monitor,
// para separar la generación de estímulos de la verificación.
class driver;

  // Referencia a la interfaz que conecta el entorno de pruebas con el DUT. "virtual" permite que una clase acceda a una interfaz de SystemVerilog.
  // No crea una interfaz nueva: permite utilizar una instancia existente.
  virtual tanh_if vif;

  // Constructor de la clase. Se ejecuta al crear el objeto. Recibe la interfaz que utilizará este driver para acceder a las señales del circuito.
  function new(virtual tanh_if vif);

    // "this.vif" es el atributo de la clase y "vif" es el argumento recibido por el constructor.
    this.vif = vif;

  endfunction


  // Aplica un dato y espera hasta después del flanco en que se espera que el DUT lo capture. El argumento "x" es un valor de 16 bits con signo.
  task capturar(input logic signed [15:0] x);

    // Espera al siguiente flanco de bajada del reloj. Se modifican las entradas en bajada para que tengan tiempo
    // de estabilizarse antes de la siguiente subida, que es cuando supone que el DUT captura sus entradas.
    @(negedge vif.Clk);

    // Coloca el dato recibido en la entrada del circuito.
    vif.X = x;

    // Activa la habilitación de captura.
    vif.EnaData = 1;

    // Espera al siguiente flanco de subida que es el instante previsto para la captura del dato.
    @(posedge vif.Clk);

    // Deja avanzar la simulación 2 ns después de la subida. Para que se ejecuten las actualizaciones del DUT correspondientes a ese flanco.
    #2ns;

  endtask


  // Desactiva la habilitación de entrada.
  // No modifica el dato X, únicamente impide nuevas capturas que dependan de EnaData.
  task desactivar();

    // Espera a una bajada para cambiar EnaData separado del flanco de subida en que el DUT captura las entradas.
    @(negedge vif.Clk);

    // Deshabilita la captura de datos.
    vif.EnaData = 0;

  endtask


  // Espera el número de flancos de subida indicado. Después de cada flanco añade una espera de 2 ns.
  // Por tanto, la tarea retorna después del último flanco contado, no exactamente en ese flanco.
  task esperar(int ciclos);

    // Repite el bloque "ciclos" veces.
    repeat (ciclos) begin

      // Espera al siguiente flanco de subida.
      @(posedge vif.Clk);

      // Espera 2 ns desde ese flanco.
      // Si el monitor observa los resultados 1 ns después de cada subida, esta espera permite continuar cuando el monitor ya ha realizado esa observación.
      // También evita leer inmediatamente en el flanco, antes de las actualizaciones no bloqueantes del DUT.
      #2ns;

    end

  endtask


  // Realiza un envío completo de un dato: lo presenta y habilita su captura, desactiva la habilitación y espera la latencia prevista del circuito.
  // Como las llamadas son secuenciales, cada tarea termina antes de comenzar la siguiente.
  task enviar(input logic signed [15:0] x);

    // Aplica X y EnaData en una bajada. Vuelve 2 ns después de la siguiente subida, cuando se espera que el dato ya haya sido capturado.
    capturar(x);

    // Espera a la siguiente bajada y pone EnaData a cero. Con la temporización prevista, esto evita que el mismo dato vuelva a capturarse en la siguiente subida.
    desactivar();

    // Espera latencia flancos de subida adicionales.
    esperar(LATENCIA);

  endtask


  // Cambia la entrada X manteniendo deshabilitada su captura. Para probar que el DUT no acepta un nuevo dato cuando EnaData vale cero.
  // Esta tarea solo aplica el estímulo; el test o monitor debe comprobar que el comportamiento sea el esperado.
  task cambiar_sin_habilitar(input logic signed [15:0] x);

    // Sincroniza el cambio de las entradas con una bajada.
    @(negedge vif.Clk);

    // Cambia el dato presente en la entrada.
    vif.X = x;

    // Mantiene deshabilitada la captura del dato.
    vif.EnaData = 0;

  endtask


  // Genera un pulso de reset activo a nivel bajo.
  // La activación se desplaza respecto al flanco de bajada para aplicar el reset entre flancos de reloj.
  task reset_asincrono();

    // Toma un flanco de bajada como referencia temporal.
    @(negedge vif.Clk);

    // Avanza 7 ns desde esa bajada, para activar el reset fuera de un flanco, pero debe comprobarse que estos 7 ns no coincidan con otra transición del reloj.
    #7ns;

    // Deshabilita la entrada de datos durante el reset.
    vif.EnaData = 0;

    // Activa el reset. Si el DUT implementa un reset asíncrono, debe responder a esta activación sin esperar a una subida del reloj.
    vif.ResetN = 0;

    // Mantiene el reset activo y deja avanzar 2 ns.
    #2ns;

    // Espera dos flancos de bajada adicionales. ResetN sigue a cero durante toda esta espera.
    // Se cuentan dos eventos de bajada, esto no significa necesariamente que hayan pasado dos períodos completos desde el instante exacto de activación del reset.
    repeat (2) @(negedge vif.Clk);

    // Desde la segunda bajada contada, espera otros 7 ns antes de liberar el reset.
    #7ns;

    // Desactiva el reset y permite que el DUT vuelva a su funcionamiento normal.
    vif.ResetN = 1;

    // Espera una subida adicional y después 2 ns, para continuar tras un flanco posterior a la liberación del reset y tras la observación prevista del monitor.
    esperar(1);

  endtask

endclass