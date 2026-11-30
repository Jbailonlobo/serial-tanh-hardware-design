//============================================================================
// scoreboard.svh  -  Scoreboard: precision y comparacion con la hoja Excel
//
//   Para cada resultado que envia el monitor:
//     - calcula el modelo de la hoja Excel y el error relativo frente a tanh
//     - Tests 01 y 03: |Y - Excel| <= EXCEL_TOL_AF LSB de 2^-8 (y frente a las
//       muestras leidas del fichero Excel, si la X es una de ellas)
//     - X fuera del dominio [-pi/2, pi/2]: error (el circuito no es valido ahi)
//     - Rango de trabajo (+-60º): error relativo < ERR_MAX (5 %)
//     - Fuera del rango de trabajo el error solo se registra (informativo)
//   Grupo de cobertura cg_entrada: rangos de X, signo y saturacion de Y.
//============================================================================
class tanh_scoreboard;

  mailbox #(tanh_transaction) mb;
  int excel_fichero [int];               // X -> Y leida del fichero de muestras Excel

  // Estadisticas por test
  int  n_res        [int];
  int  max_dif_excel[int];
  real max_err_trab [int];
  real max_err_fuera[int];
  int  n_fuera_5pc  [int];

  // Variables muestreadas por la cobertura
  int x_val, y_val;

  covergroup cg_entrada;
    option.per_instance = 1;
    cp_signo: coverpoint x_val {
      bins negativo = {[-32768:-1]};
      bins cero     = {0};
      bins positivo = {[1:32767]};
    }
    cp_rango: coverpoint x_val {
      bins un_codigo   = {-1, 1};
      bins bajo        = {[-8191:-2], [2:8191]};          // |x| < 0,5
      bins medio       = {[-16384:-8192], [8192:16384]};  // 0,5 <= |x| <= 1
      bins borde_trab  = {[X_TRAB_MIN:-16385], [16385:X_TRAB_MAX]}; // 1 < |x| <= 60º
      bins fuera_trab  = {[X_DOM_MIN:X_TRAB_MIN-1], [X_TRAB_MAX+1:X_DOM_MAX]}; // hasta pi/2
      ignore_bins fuera_dominio = {[-32768:X_DOM_MIN-1], [X_DOM_MAX+1:32767]};
    }
    cx_signo_rango: cross cp_signo, cp_rango {
      ignore_bins cero = binsof(cp_signo.cero);
    }
    cp_y: coverpoint y_val {
      bins negativa = {[-32768:-1]};
      bins cero     = {0};
      bins positiva = {[1:32767]};
    }
  endgroup

  function new(mailbox #(tanh_transaction) mb);
    this.mb    = mb;
    cg_entrada = new();
  endfunction

  task run();
    fork
      forever begin
        tanh_transaction tr;
        mb.get(tr);
        procesar(tr);
      end
    join_none
  endtask

  function void procesar(tanh_transaction tr);
    int  id  = tr.test_id;
    int  dif;
    real err;

    if (!n_res.exists(id)) begin
      n_res[id] = 0; max_dif_excel[id] = 0; max_err_trab[id] = 0.0;
      max_err_fuera[id] = 0.0; n_fuera_5pc[id] = 0;
    end
    n_res[id]++;

    tr.y_excel = modelo_excel(tr.x);
    dif = int'(tr.y) - tr.y_excel;
    if (dif < 0) dif = -dif;
    if (dif > max_dif_excel[id]) max_dif_excel[id] = dif;
    err = tr.err_rel();

    // ---- Dominio de entrada ----
    tb_report::check(id, en_dominio(tr.x), "SCB",
      $sformatf("X = %0d dentro del dominio [-pi/2, pi/2]", tr.x));

    // ---- Comparacion con la hoja Excel (Tests 01 y 03) ----
    if (id == 1 || id == 3)
      tb_report::check(id, dif <= EXCEL_TOL, "SCB",
        $sformatf("X = %0d: |Y - Excel| = %0d codigos Q2.14 = %0.2f LSB de 2^-%0d (max %0d)",
                  tr.x, dif, real'(dif)/LSB_nFrac_Aux_D, nFrac_Aux_D, EXCEL_TOL_nFrac_Aux_D));

    if (excel_fichero.exists(int'(tr.x))) begin
      int d2 = int'(tr.y) - excel_fichero[int'(tr.x)];
      if (d2 < 0) d2 = -d2;
      tb_report::check(id, d2 <= EXCEL_TOL, "SCB",
        $sformatf("Muestra del fichero Excel X = %0d: Y = %0d, Excel = %0d (|dif| = %0.2f LSB de 2^-%0d)",
                  tr.x, tr.y, excel_fichero[int'(tr.x)], real'(d2)/LSB_nFrac_Aux_D, nFrac_Aux_D));
    end

    // ---- Precision ----
    if (en_rango_trabajo(tr.x)) begin
      if (err > max_err_trab[id]) max_err_trab[id] = err;
      tb_report::check(id, err < ERR_MAX, "SCB",
        $sformatf("X = %8.5f: error relativo %6.3f %% (max %0.1f %% en el rango de trabajo)",
                  tr.x_real(), 100.0*err, 100.0*ERR_MAX));
    end else begin
      if (err > max_err_fuera[id]) max_err_fuera[id] = err;
      if (err >= ERR_MAX) n_fuera_5pc[id]++;
    end

    // Tabla detallada del Test 01 (barrido de -pi/2 a pi/2)
    if (id == 1)
      tb_report::info("SCB", $sformatf("x=%8.4f rad  X=%6d  Y=%6d  Excel=%6d  tanh=%8.5f  err=%7.3f%% %s",
                      tr.x_real(), tr.x, tr.y, tr.y_excel, tanh_r(tr.x_real()), 100.0*err,
                      en_rango_trabajo(tr.x) ? "" : "(fuera de +-60 grados)"), 1);

    x_val = tr.x;
    y_val = tr.y;
    cg_entrada.sample();
  endfunction

  function void resumen_test(int id);
    if (!n_res.exists(id)) begin
      tb_report::info("SCB", $sformatf("Test %02d: sin resultados", id), 0);
      return;
    end
    tb_report::info("SCB", $sformatf("Test %02d: %0d resultados | max |Y-Excel| = %0d codigos Q2.14 | error max rango trabajo = %0.3f %% | fuera del rango: error max = %0.2f %%, %0d muestras >= 5 %%",
                    id, n_res[id], max_dif_excel[id], 100.0*max_err_trab[id],
                    100.0*max_err_fuera[id], n_fuera_5pc[id]), 0);
  endfunction

endclass
