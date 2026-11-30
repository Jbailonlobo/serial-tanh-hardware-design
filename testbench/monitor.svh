//============================================================================
// monitor.svh  -  Monitor: observa la interfaz y comprueba el protocolo
//
//   Mantiene un modelo del protocolo (libre / ocupado) a partir de lo que ve
//   en la interfaz, sin mirar el interior del DUT:
//     - EnaData = 1 estando libre        -> captura (se guarda X)
//     - EnaData = 1 estando ocupado      -> peticion que debe ignorarse
//     - El resultado debe llegar LAT ciclos despues de la captura, con
//       DataValid durante un solo ciclo y Y igual al modelo bit a bit
//     - DataValid en cualquier otro momento es un error (adelanto, retraso,
//       pulso prolongado o resultado espontaneo)
//     - Y no puede cambiar si DataValid = 0
//     - Un reset cancela la operacion en curso: su resultado no debe salir
//   Cada resultado se envia al scoreboard por un mailbox.
//============================================================================
class tanh_monitor;

  virtual tanh_if vif;
  mailbox #(tanh_transaction) mb_sb;

  // Estado del modelo de protocolo
  int                 ciclo      = 0;    // flancos observados
  bit                 ocupado    = 0;
  int                 ciclo_cap  = 0;
  int                 id_cap     = 0;
  logic signed [15:0] x_cap;
  logic signed [15:0] y_hold     = 0;
  bit                 reset_visto = 0;
  bit                 inicializado = 0;  // se ha visto el primer reset
  int                 ultima_cap = -1000;

  // Contadores (los usa el test para sus criterios)
  int n_capturas   = 0;
  int n_resultados = 0;
  int n_ignoradas  = 0;
  int n_canceladas = 0;
  tanh_transaction resultados[$];        // historico de resultados
  int              capturas[$];          // ciclos de captura

  // Variables muestreadas por la cobertura
  int fase_ignorada;                     // ciclo de calculo en que llega una peticion ignorada
  int fase_reset;                        // ciclo de calculo en que llega un reset (0 = libre)
  int separacion;                        // ciclos entre capturas consecutivas

  // ---- Grupo de cobertura de protocolo ----
  covergroup cg_ocupado;
    option.per_instance = 1;
    cp_fase: coverpoint fase_ignorada {
      bins ciclo_1    = {1};
      bins ciclo_6    = {6};
      bins ciclo_12   = {12};
      bins otros      = {[2:5], [7:11], 13};
    }
  endgroup

  covergroup cg_reset_ritmo;
    option.per_instance = 1;
    cp_reset: coverpoint fase_reset {
      bins libre      = {0};
      bins ciclo_1    = {1};
      bins ciclo_6    = {6};
      bins ciclo_12   = {12};
      bins otros      = {[2:5], [7:11], 13};
    }
  endgroup

  covergroup cg_separacion;
    option.per_instance = 1;
    cp_sep: coverpoint separacion {
      bins ritmo_maximo = {LAT + 1};
      bins con_reposo   = {[LAT + 2 : LAT + 10]};
      bins larga        = {[LAT + 11 : $]};
    }
  endgroup

  function new(virtual tanh_if vif, mailbox #(tanh_transaction) mb_sb);
    this.vif   = vif;
    this.mb_sb = mb_sb;
    cg_ocupado     = new();
    cg_reset_ritmo = new();
    cg_separacion  = new();
  endfunction

  task run();
    fork
      vigilar_reset();
      observar();
    join_none
  endtask

  // Detecta el flanco de bajada de ResetN aunque ocurra entre flancos de reloj
  task vigilar_reset();
    forever begin
      @(negedge vif.ResetN);
      reset_visto = 1;
      fase_reset  = ocupado ? (ciclo - ciclo_cap) : 0;
      cg_reset_ritmo.sample();
      tb_report::info("MON", $sformatf("Reset detectado (%s)",
                      ocupado ? $sformatf("en el ciclo %0d del calculo", fase_reset) : "circuito libre"), 1);
    end
  endtask

  task observar();
    logic               ena, dv, rst;
    logic signed [15:0] x, y;
    tanh_transaction    tr;
    forever begin
      @(vif.mon_cb);
      ciclo++;
      ena = vif.mon_cb.EnaData;
      dv  = vif.mon_cb.DataValid;
      x   = vif.mon_cb.X;
      y   = vif.mon_cb.Y;
      rst = vif.mon_cb.ResetN;

      // Hasta el primer reset las salidas del DUT no estan definidas
      if (!inicializado && !reset_visto && rst === 1'b1) continue;

      // ---------- Reset: cancela la operacion en curso ----------
      if (reset_visto || rst !== 1'b1) begin
        inicializado = 1;
        if (ocupado) begin
          n_canceladas++;
          tb_report::info("MON", $sformatf("Operacion con X = %0d cancelada por reset", x_cap), 1);
        end
        ocupado     = 0;
        y_hold      = 0;
        reset_visto = 0;
        if (dv === 1'b1)
          tb_report::check(tb_report::cur_test, 0, "MON", "DataValid = 1 durante el reset");
        continue;
      end

      // ---------- Resultado ----------
      if (ocupado && (ciclo == ciclo_cap + LAT + 1)) begin
        ocupado = 0;
        if (dv !== 1'b1) begin
          tb_report::check(id_cap, 0, "MON",
            $sformatf("DataValid no llega %0d ciclos despues de capturar X = %0d (retraso o muestra perdida)", LAT, x_cap));
        end else begin
          tr                 = new(x_cap);
          tr.test_id         = id_cap;
          tr.y               = y;
          tr.y_serie         = modelo_serie(x_cap);
          tr.ciclo_captura   = ciclo_cap;
          tr.ciclo_resultado = ciclo;
          tr.latencia        = ciclo - ciclo_cap - 1;
          n_resultados++;
          resultados.push_back(tr);
          y_hold = y;
          tb_report::check(id_cap, y === tr.y_serie, "MON",
            $sformatf("Bit a bit con el modelo serie: X = %0d -> Y = %0d (esperado %0d)", x_cap, y, tr.y_serie));
          tb_report::info("MON", $sformatf("Resultado: %s", tr.convert2string()), 2);
          mb_sb.put(tr);
        end
      end
      else if (dv === 1'b1) begin
        y_hold = y;
        tb_report::check(tb_report::cur_test, 0, "MON",
          $sformatf("DataValid inesperado con Y = %0d (adelanto, pulso prolongado o resultado espontaneo)", y));
      end

      // ---------- Y estable sin DataValid ----------
      if (dv !== 1'b1 && y !== y_hold)
        tb_report::check(tb_report::cur_test, 0, "MON",
          $sformatf("Y cambia de %0d a %0d con DataValid = 0", y_hold, y));

      // ---------- Peticiones ----------
      if (ena === 1'b1) begin
        if (!ocupado) begin
          separacion = ciclo - ultima_cap;
          if (ultima_cap > 0) cg_separacion.sample();
          ocupado    = 1;
          ciclo_cap  = ciclo;
          ultima_cap = ciclo;
          x_cap      = x;
          id_cap     = tb_report::cur_test;
          n_capturas++;
          capturas.push_back(ciclo);
          tb_report::info("MON", $sformatf("Captura de X = %0d (%8.5f)", x, a_real(x)), 2);
        end else begin
          n_ignoradas++;
          fase_ignorada = ciclo - ciclo_cap;
          cg_ocupado.sample();
          tb_report::info("MON", $sformatf("EnaData con X = %0d en el ciclo %0d del calculo: debe ignorarse",
                                           x, fase_ignorada), 1);
        end
      end
    end
  endtask

endclass
