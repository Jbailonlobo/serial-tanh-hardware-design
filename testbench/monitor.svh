// Monitor: observa las entradas y salidas del DUT, comprueba el protocolo y envía al scoreboard las transacciones que han producido un resultado.
class monitor;

  // Interfaz virtual para acceder a las señales del DUT.
  virtual tanh_if vif;

  // Buzón por el que se envían las transacciones completadas.
  mailbox #(transaction) recibidos;

  // Transacción capturada cuyo resultado todavía se está esperando.
  transaction pendiente;

  // Contadores de ciclos y eventos observados.
  int ciclo = 0, capturas = 0, resultados = 0, ignoradas = 0, canceladas = 0;

  // Scoreboard utilizado para registrar la cobertura del protocolo.
  scoreboard sb;

  // Ciclo de la última captura. -1 indica que aún no hay una captura previa.
  int ultimo_ciclo_captura = -1;

  // Número de ciclos transcurridos entre dos capturas consecutivas.
  int separacion = 0;

  // Etiqueta que se copia en cada transacción al capturarla.
  int etiqueta_grados = 999;

  // Último valor observado en Y, utilizado para comprobar su estabilidad.
  logic signed [15:0] ultimo_y = '0;


  // El constructor recibe y guarda las referencias a la interfaz, al buzón de resultados y al scoreboard.
  function new(virtual tanh_if vif, mailbox #(transaction) recibidos, scoreboard sb);
    this.vif = vif;
    this.recibidos = recibidos;
    pendiente = null;
    this.sb = sb;
  endfunction


  // Vigila la activación del reset de forma asíncrona, no necesita esperar a un flanco del reloj.
  task observar_reset();
    forever begin

      // ResetN es activo a nivel bajo, su flanco descendente activa el reset.
      @(negedge vif.ResetN);

      // Registra el reset y cuántos ciclos llevaba esperando la operación pendiente.
      // Si no había ninguna operación pendiente, registra 0.
      sb.registrar_protocolo(REINICIO, (pendiente == null) ? 0 : ciclo - pendiente.ciclo_captura);

      // Cuenta las operaciones que se cancelan por el reset.
      if (pendiente != null) canceladas++;

      // Descarta la operación pendiente y reinicia las referencias utilizadas para comprobar la separación y la estabilidad de Y.
      pendiente = null;
      ultimo_ciclo_captura = -1;
      ultimo_y = '0;

      // Los contadores acumulados y el contador de ciclos se conservan.
    end
  endtask


  // Observa el funcionamiento del DUT en cada flanco ascendente.
  task run();

    // Ciclos transcurridos desde la captura de la operación pendiente.
    int ciclos_transcurridos;

    // Valor que debería tener DataValid en este ciclo 0 o 1.
    bit publicacion_esperada;

    //El monitor debe vigilar el circuito durante toda la simulación
    forever begin
      // Espera al siguiente flanco ascendente.
      @(posedge vif.Clk);

      // Espera para observar las señales después de que se hayan aplicado las asignaciones no bloqueantes del DUT.
      #1ns;
      // Cuenta un nuevo ciclo de reloj, incluso si el reset está activo.
      ciclo++;

      // Si ResetN vale 0, el reset está activo. Salta las comprobaciones y vuelve a esperar el siguiente flanco.      
      if (!vif.ResetN) continue;

      // Por defecto, no se espera un resultado en este ciclo.
      publicacion_esperada = 0;

      // Si hay una operación cuyo resultado todavía estamos esperando...
      if (pendiente != null) begin

        // Calcula los ciclos que han pasado desde que se capturó su entrada.
        ciclos_transcurridos = ciclo - pendiente.ciclo_captura;

        // Mientras hay una operación pendiente, las nuevas peticiones se consideran ignoradas y no sustituyen a la operación actual.
        if (vif.EnaData) begin
          ignoradas++;
          sb.registrar_protocolo(IGNORADA, ciclos_transcurridos);
        end

        // Cuando han pasado los 13 ciclos que debe tardar el cálculo.
        if (ciclos_transcurridos == LATENCIA) begin
          // En este ciclo esperamos que el circuito entregue un resultado válido.
          publicacion_esperada = 1;

          // Comprueba que el circuito ha puesto DataValid a 1.
          informe::comprobar(pendiente.test_id, vif.DataValid === 1'b1, "Han pasado 13 ciclos desde la captura y DataValid no vale 1");

          // Solo envía la transacción si el resultado está marcado como válido en el ciclo esperado.
          if (vif.DataValid === 1'b1) begin
            // Guarda en la transacción el resultado obtenido del circuito.
            pendiente.y = vif.Y;

            // Guarda cuántos ciclos ha tardado en llegar.
            pendiente.latencia = ciclos_transcurridos;

            // Envía la transacción por el buzón para que se compruebe su resultado.
            recibidos.put(pendiente);

            // Cuenta un resultado recibido.
            resultados++;
            // Registra que el circuito ha entregado un resultado y su latencia.
            sb.registrar_protocolo(RESULTADO, ciclos_transcurridos);
          end

          // Libera la referencia a la operación al terminar su plazo, incluso si DataValid no se ha activado.
          pendiente = null;
        end

      // Este else pertenece a: if (pendiente != null). Por tanto, solo entra aquí si no hay ninguna operación pendiente y EnaData está activo, 
      // indicando una nueva petición de entrada.
      end else if (vif.EnaData) begin

        // Crea una nueva transacción para guardar los datos de esta operación y el monitor registra la entrada que observa.
        pendiente = new();

        // Guarda el valor de entrada X observado en la interfaz. Cuando llegue el resultado, se guardará en esta misma transacción, para que queden asociados la entrada y su resultado.
        pendiente.x = vif.X;

        // Guarda el identificador del test al que pertenece esta operación.
        pendiente.test_id = vif.test_id;

        // Guarda el ciclo en el que se captura la entrada, porque despues se utilizará para calcular cuantos ciclos han pasado.
        pendiente.ciclo_captura = ciclo;

        // Copia la etiqueta actual en la transacción para identificar o clasificar esta entrada según su uso en el test.
        pendiente.etiqueta_grados = etiqueta_grados;

        // Aumenta en uno el número total de entradas capturadas.
        capturas++;

        // Calcula cuántos ciclos han pasado entre esta captura y la anterior, es deicr, ciclos entre dos entradas capturadas.
        // Si ultimo_ciclo_captura es negativo, no hay una captura anterior desde el inicio o desde el último reset, por lo que se guarda 0.
        // Si existe una captura anterior, se resta su ciclo al ciclo actual.
        separacion = (ultimo_ciclo_captura < 0) ? 0 : ciclo - ultimo_ciclo_captura;

        // Esta comprobación solo se realiza en el test 6 y si existe una captura anterior con la que comparar la actual.
        if (vif.test_id == 6 && ultimo_ciclo_captura >= 0)

          // Comprueba que las dos capturas estén separadas exactamente  14 ciclos de reloj. Si no se cumple, la comprobación falla con el mensaje indicado.
          informe::comprobar( 6, separacion == 14, "Las capturas no están separadas 14 periodos");

        // Guarda el ciclo de esta captura como referencia para la siguiente. Se actualiza después de calcular la separación para no perder  el ciclo de la captura anterior antes de utilizarlo.
        ultimo_ciclo_captura = ciclo;

        // Registra en el scoreboard que se ha capturado una nueva entrada.
        sb.registrar_protocolo(CAPTURA, 0, separacion);

        // La transacción queda pendiente de recibir el resultado y Su campo "y" se rellenara cuando se observe DataValid = 1 en el ciclo en el que se espera la respuesta.
      end

      // Comprueba que DataValid vale 1 solo en el ciclo en que debe llegar el resultado (13 ciclos después de capturar la entrada) y que vale 0 en los demás ciclos.
      // publicacion_esperada indica ese valor esperado, 1 si toca resultado y 0 si no.
      informe::comprobar( vif.test_id, vif.DataValid === publicacion_esperada, "DataValid anticipado o sin peticion");

      // Si el circuito no indica un resultado válido, su salida Y debe mantenerse igual que en el ciclo anterior, guardado en ultimo_y.
      // Si Y cambia sin que DataValid valga 1, la comprobación falla.      
      if (vif.DataValid !== 1'b1)
        informe::comprobar( vif.test_id, vif.Y === ultimo_y, "Y cambia sin resultado valido");

      // Guarda Y como referencia para la comprobación del siguiente ciclo.
      ultimo_y = vif.Y;
    end
  endtask

endclass