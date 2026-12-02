
`timescale 1ns/1ps

program automatic tanh_test (tanh_if vif); //definimos testbench
  import tanh_pkg::*;

  mailbox #(tanh_transaction) mb_sb;
  tanh_driver     drv;
  tanh_monitor    mon;
  tanh_scoreboard sb;
  string          excel_file;

  // --------------------------------------------------------------------------
  // Utilidades
  // --------------------------------------------------------------------------
  // Comprueba cuantos resultados ha publicado el monitor desde 'n0'
  function automatic void comprobar_resultados(int id, int n0, int esperados);
    tb_report::check(id, (mon.n_resultados - n0) == esperados, "TEST",
      $sformatf("Numero de resultados: %0d (esperados %0d)", mon.n_resultados - n0, esperados));
  endfunction

  function automatic tanh_transaction resultado(int i);   // i-esimo desde el final (0 = ultimo)
    return mon.resultados[mon.resultados.size() - 1 - i];
  endfunction

  // --------------------------------------------------------------------------
  // TEST 07 - Reset inicial asincrono
  // --------------------------------------------------------------------------
  task automatic test07();
    tb_report::set_test(7, "Reset inicial asincrono");
    drv.esperar(2);
    drv.reset_asincrono(7, T_CLK/4, 2);     // entre flancos, 2 flancos activo
    drv.esperar(2);
  endtask

  // --------------------------------------------------------------------------
  // TEST 01 - Precision en x en [-pi/2, +pi/2], pasos de 0,1 rad
  // --------------------------------------------------------------------------
  task automatic test01();
    real x;
    int  n0 = mon.n_resultados, n = 0;
    tb_report::set_test(1, "Precision en [-pi/2, pi/2] (pasos de 0,1 rad) frente a Excel");
    for (int k = 0; ; k++) begin
      x = -PI/2.0 + 0.1*k;
      if (x > PI/2.0) x = PI/2.0;
      drv.enviar(16'($rtoi($floor(x * ESCALA))));   // cuantizacion como en Excel
      drv.esperar(LAT);
      n++;
      if (x >= PI/2.0) break;
    end
    drv.esperar(3);
    comprobar_resultados(1, n0, n);
    sb.resumen_test(1);
    if (sb.n_fuera_5pc.exists(1) && sb.n_fuera_5pc[1] > 0)
      tb_report::anotar(1, $sformatf("error < 5 %% solo en +-60 grados; %0d puntos fuera de ese rango superan el 5 %% (max %0.1f %%)",
                                     sb.n_fuera_5pc[1], 100.0*sb.max_err_fuera[1]));
  endtask

  // --------------------------------------------------------------------------
  // TEST 02 - EnaData controla la lectura
  // --------------------------------------------------------------------------
  task automatic test02();
    int n0 = mon.n_resultados;
    tb_report::set_test(2, "EnaData controla la lectura de un nuevo valor");
    drv.enviar(16'sd8192);
    repeat (15) begin                      // X cambia, EnaData = 0
      drv.poner_x(16'($urandom()));
      drv.esperar(1);
    end
    drv.enviar(-16'sd8192);
    drv.esperar(LAT + 3);
    comprobar_resultados(2, n0, 2);
    if (mon.n_resultados - n0 == 2) begin
      tb_report::check(2, resultado(1).x == 16'sd8192,  "TEST", $sformatf("Primer resultado de X = %0d (esperado 8192)",  resultado(1).x));
      tb_report::check(2, resultado(0).x == -16'sd8192, "TEST", $sformatf("Segundo resultado de X = %0d (esperado -8192)", resultado(0).x));
    end
  endtask

  // --------------------------------------------------------------------------
  // TEST 03 - Aritmetica, casos dirigidos y 25 muestras del Excel
  // --------------------------------------------------------------------------
  task automatic test03();
    logic signed [15:0] dirigidos[11] = '{0, 1, -1, 4096, -4096, 8192, -8192, 16384, -16384,
                                        16'(X_TRAB_MAX), 16'(X_TRAB_MIN)};
    int    fd, n0, n_excel = 0, xe, ye;
    real   grados, th;
    string linea;
    tb_report::set_test(3, "Aritmetica: casos dirigidos y 25 muestras del Excel");
    n0 = mon.n_resultados;
    foreach (dirigidos[i]) begin
      drv.enviar(dirigidos[i]);
      drv.esperar(LAT);
    end

    fd = $fopen(excel_file, "r");
    if (fd == 0) begin
      tb_report::check(3, 0, "TEST", {"No se puede abrir el fichero de muestras Excel: ", excel_file});
    end else begin
      while (!$feof(fd)) begin
        if ($fgets(linea, fd) == 0) break;
        if (linea.len() < 3 || linea.substr(0, 0) == "#") continue;
        if ($sscanf(linea, "%f %d %d %f", grados, xe, ye, th) >= 3) begin
          sb.excel_fichero[xe] = ye;
          tb_report::check(3, ye == modelo_excel(16'(xe)), "TEST",
            $sformatf("Fichero Excel %0.0f grados: Y = %0d, modelo Excel del testbench = %0d", grados, ye, modelo_excel(16'(xe))));
          drv.enviar(16'(xe));
          drv.esperar(LAT);
          n_excel++;
        end
      end
      $fclose(fd);
      tb_report::check(3, n_excel == 25, "TEST", $sformatf("Muestras leidas del Excel: %0d (esperadas 25)", n_excel));
    end
    drv.esperar(3);
    comprobar_resultados(3, n0, $size(dirigidos) + n_excel);
    sb.resumen_test(3);
  endtask

  // --------------------------------------------------------------------------
  // TEST 04 - Muestra capturada y entradas durante la ocupacion
  // --------------------------------------------------------------------------
  task automatic test04();
    int fases[3] = '{1, 6, 12};
    int n0, ign0;
    tb_report::set_test(4, "Muestra capturada y peticiones durante la ocupacion");
    foreach (fases[i]) begin
      n0   = mon.n_resultados;
      ign0 = mon.n_ignoradas;
      drv.enviar(16'sd8192);                 // captura en el flanco E
      drv.poner_x(-16'sd8192);               // la entrada cambia inmediatamente
      drv.esperar(fases[i] - 1);
      drv.enviar(-16'sd8192);                // EnaData muestreado en el flanco E + fase
      drv.esperar(LAT - fases[i]);           // flanco E + 13
      drv.esperar(5);                        // observar tras el resultado (X = -8192, EnaData = 0)
      comprobar_resultados(4, n0, 1);
      if (mon.n_resultados - n0 == 1) begin
        tb_report::check(4, resultado(0).x == 16'sd8192, "TEST",
          $sformatf("Peticion en el ciclo %0d: resultado de X = %0d (esperado 8192)", fases[i], resultado(0).x));
        tb_report::check(4, resultado(0).latencia == LAT, "TEST",
          $sformatf("Latencia %0d ciclos (esperada %0d)", resultado(0).latencia, LAT));
      end
      tb_report::check(4, mon.n_ignoradas - ign0 == 1, "TEST",
        $sformatf("Peticion en el ciclo %0d ignorada por el monitor: %0d", fases[i], mon.n_ignoradas - ign0));
    end
  endtask

  // --------------------------------------------------------------------------
  // TEST 05 - Reset durante el calculo y recuperacion
  // --------------------------------------------------------------------------
  task automatic test05();
    int fases[3] = '{1, 6, 12};
    int n0, c0;
    tb_report::set_test(5, "Reset durante el calculo y recuperacion");
    foreach (fases[i]) begin
      n0 = mon.n_resultados;
      c0 = mon.n_canceladas;
      drv.enviar(16'sd12000);                // captura en el flanco E
      drv.esperar(fases[i]);                 // tras el flanco E + fase
      drv.reset_asincrono(5, T_CLK/4, 1);    // comprueba salidas a 0 a los 2 ns
      drv.esperar(14);
      drv.enviar(-16'sd8192);
      drv.esperar(LAT + 3);
      tb_report::check(5, mon.n_canceladas - c0 == 1, "TEST",
        $sformatf("Reset tras el ciclo %0d: operaciones canceladas = %0d (esperada 1)", fases[i], mon.n_canceladas - c0));
      comprobar_resultados(5, n0, 1);        // solo la operacion nueva
      if (mon.n_resultados - n0 == 1) begin
        tb_report::check(5, resultado(0).x == -16'sd8192, "TEST",
          $sformatf("Resultado publicado de X = %0d (esperado -8192, no el cancelado)", resultado(0).x));
        tb_report::check(5, resultado(0).latencia == LAT, "TEST",
          $sformatf("Latencia tras el reset: %0d ciclos (esperada %0d)", resultado(0).latencia, LAT));
      end
    end
  endtask

  // --------------------------------------------------------------------------
  // TEST 06 - Latencia y ritmo maximo
  // --------------------------------------------------------------------------
  task automatic test06();
    logic signed [15:0] muestras[4] = '{6000, -10000, 14000, -16000};
    int n0 = mon.n_resultados;
    int k0 = mon.capturas.size();
    tb_report::set_test(6, "Latencia y ritmo maximo (capturas cada 14 ciclos)");
    foreach (muestras[i]) begin
      drv.enviar(muestras[i]);
      drv.esperar(LAT);                      // la siguiente captura cae en el flanco 14
    end
    drv.esperar(3);
    comprobar_resultados(6, n0, 4);
    for (int i = k0 + 1; i < mon.capturas.size(); i++)
      tb_report::check(6, mon.capturas[i] - mon.capturas[i-1] == LAT + 1, "TEST",
        $sformatf("Separacion entre capturas: %0d ciclos (esperada %0d)", mon.capturas[i] - mon.capturas[i-1], LAT + 1));
    for (int i = 0; i < mon.n_resultados - n0 && i < 4; i++) begin
      tb_report::check(6, resultado(i).latencia == LAT, "TEST",
        $sformatf("X = %0d: latencia %0d ciclos (esperada %0d)", resultado(i).x, resultado(i).latencia, LAT));
      tb_report::check(6, resultado(i).x == muestras[3 - i], "TEST",
        $sformatf("Resultado %0d corresponde a X = %0d (esperado %0d)", 3 - i, resultado(i).x, muestras[3 - i]));
    end
  endtask

  // --------------------------------------------------------------------------
  // TEST 08 - Transacciones aleatorias
  // --------------------------------------------------------------------------
  task automatic test08();
    tanh_transaction tr = new();
    int n0 = mon.n_resultados;
    tb_report::set_test(8, $sformatf("%0d transacciones aleatorias en [-pi/2, pi/2] (semilla %0d)", N_RAND, SEMILLA));
    tr.srandom(SEMILLA);
    repeat (N_RAND) begin
      tb_report::check(8, tr.randomize(), "TEST", "randomize() de la transaccion");
      tb_report::info("TEST", $sformatf("Aleatoria: X = %6d (%8.5f) %s espera = %0d", tr.x, tr.x_real(),
                      tr.en_trabajo ? "[trabajo]" : "[fuera]  ", tr.espera), 2);
      drv.enviar_tr(tr);
    end
    drv.esperar(3);
    comprobar_resultados(8, n0, N_RAND);
    sb.resumen_test(8);
  endtask
  
  // --------------------------------------------------------------------------
  // TEST 09 - Error por angulo en x en [-pi/3, +pi/3] (+-60 grados), pasos de 0,1 rad
  // --------------------------------------------------------------------------
  task automatic test09();
    real x;
    logic signed [15:0] xin;
    logic signed [15:0] enviadas[$];
    int  n0 = mon.n_resultados, n = 0;

    tb_report::set_test(9, "Error por angulo en [-pi/3, pi/3] (+-60 grados, pasos de 0,1 rad) frente a tanh(x)");
    for (int k = 0; ; k++) begin
      x = -PI/3.0 + 0.1*k;
      if (x > PI/3.0) x = PI/3.0;
      xin = 16'($rtoi($floor(x * ESCALA)));        // cuantizacion como en Excel
      enviadas.push_back(xin);
      drv.enviar(xin);
      drv.esperar(LAT);
      n++;
      if (x >= PI/3.0) break;
    end
    drv.esperar(3);
    comprobar_resultados(9, n0, n);

    // Cada resultado corresponde, en orden, a la X enviada
    if (mon.n_resultados - n0 == n)
      for (int i = 0; i < n; i++)
        tb_report::check(9, resultado(n - 1 - i).x == enviadas[i], "TEST",
          $sformatf("Resultado %0d corresponde a X = %0d (esperado %0d)",
                    i, resultado(n - 1 - i).x, enviadas[i]));

    sb.resumen_test(9);
    //sb.tabla_errores(9);                           // tabla por angulo (en el scoreboard)
  endtask
  
    // --------------------------------------------------------------------------
  // TEST 09 - Precision en x en [-pi/3, +pi/3], pasos de 0,1 rad
  // --------------------------------------------------------------------------
/*  task automatic test09();
    real x, xq, y_dut, y_ref, err;
    logic signed [15:0] xin;
    int  n0 = mon.n_resultados, n = 0, n_falla = 0;
    // datos para la tabla
    real t_x[$], t_y[$], t_ref[$], t_err[$];

    tb_report::set_test(1, "Precision en [-pi/3, pi/3] (pasos de 0,1 rad) frente a Excel");
    for (int k = 0; ; k++) begin
      x = -PI/3.0 + 0.1*k;
      if (x > PI/3.0) x = PI/3.0;
      xin = 16'($rtoi($floor(x * ESCALA)));        // cuantizacion como en Excel
      drv.enviar(xin);
      drv.esperar(LAT);

      // --- muestra para la tabla (Y se mantiene hasta el siguiente resultado)
      xq    = real'(xin) / ESCALA;                  // X realmente aplicada
      y_dut = real'($signed(vif.Y)) / ESCALA;       // <-- ajusta "vif" si tu handle se llama distinto
      y_ref = $tanh(xq);
      err   = (y_ref != 0.0) ? (y_dut - y_ref) / y_ref : (y_dut - y_ref);
      if (err < 0.0) err = -err;
      t_x.push_back(xq); t_y.push_back(y_dut); t_ref.push_back(y_ref); t_err.push_back(err);

      n++;
      if (x >= PI/3.0) break;
    end
    drv.esperar(3);
    comprobar_resultados(1, n0, n);
    sb.resumen_test(1);

    // --- Tabla de resultados por angulo --------------------------------------
    $display("");
    $display("  TEST 01 - Error por angulo (umbral 5 %%)");
    $display("  +-----+----------+----------+------------+------------+----------+--------+");
    $display("  |  #  |  x (rad) |  x (deg) |   Y DUT    | tanh(x)    | error %%  | estado |");
    $display("  +-----+----------+----------+------------+------------+----------+--------+");
    foreach (t_x[i]) begin
      bit falla = (t_err[i] > 0.05);
      if (falla) n_falla++;
      $display("  | %3d | %8.4f | %8.2f | %10.6f | %10.6f | %8.3f | %s |",
               i, t_x[i], t_x[i]*180.0/PI, t_y[i], t_ref[i], 100.0*t_err[i],
               falla ? "FALLA " : "  OK  ");
    end
    $display("  +-----+----------+----------+------------+------------+----------+--------+");

    // --- Resumen: solo los angulos que fallan ---------------------------------
    if (n_falla == 0)
      $display("  Ningun angulo supera el 5 %% de error (%0d puntos).", n);
    else begin
      $display("  %0d de %0d angulos superan el 5 %%:", n_falla, n);
      foreach (t_x[i])
        if (t_err[i] > 0.05)
          $display("    -> x = %8.4f rad (%7.2f grados): error = %0.2f %%",
                   t_x[i], t_x[i]*180.0/PI, 100.0*t_err[i]);
    end
    $display("");

    if (sb.n_fuera_5pc.exists(1) && sb.n_fuera_5pc[1] > 0)
      tb_report::anotar(1, $sformatf("error < 5 %% solo en +-60 grados; %0d puntos fuera de ese rango superan el 5 %% (max %0.1f %%)",
                                     sb.n_fuera_5pc[1], 100.0*sb.max_err_fuera[1]));
  endtask
*/
  // --------------------------------------------------------------------------
  // Secuencia principal
  // --------------------------------------------------------------------------
  initial begin
    int v;
    if ($value$plusargs("VERB=%d", v)) tb_report::verbosity = v;
    if (!$value$plusargs("EXCEL=%s", excel_file)) excel_file = EXCEL_FILE_DEF;

    mb_sb = new();
    drv   = new(vif);
    mon   = new(vif, mb_sb);
    sb    = new(mb_sb);

    drv.init();
    mon.run();
    sb.run();

    test07();      // reset inicial (primero, para inicializar el circuito)
    test01();
    test02();
    test03();
    test04();
    test05();
    test06();
    test08();
    test09();

    drv.esperar(5);
    $display("");
    $display(" Cobertura funcional:");
    $display("   cg_entrada     (X, signo, Y)            = %6.2f %%", sb.cg_entrada.get_inst_coverage());
    $display("   cg_ocupado     (peticiones ignoradas)   = %6.2f %%", mon.cg_ocupado.get_inst_coverage());
    $display("   cg_reset_ritmo (fase del reset)         = %6.2f %%", mon.cg_reset_ritmo.get_inst_coverage());
    $display("   cg_separacion  (ritmo de capturas)      = %6.2f %%", mon.cg_separacion.get_inst_coverage());
    $display(" Monitor: %0d capturas, %0d resultados, %0d peticiones ignoradas, %0d operaciones canceladas",
             mon.n_capturas, mon.n_resultados, mon.n_ignoradas, mon.n_canceladas);
    tb_report::informe_final();
    $finish;
  end

endprogram
