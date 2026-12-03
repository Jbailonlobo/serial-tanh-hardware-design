class scoreboard;

  mailbox #(transaction) recibidos;

  int excel [int];

  int muestras [1:N_TESTS] = '{default:0};

  int dentro = 0, fuera = 0, fuera_mayor5 = 0;

  int filas_excel = 0, diferentes_excel = 0;
  real max_error_dentro = 0.0, max_error_fuera = 0.0;

  int n_diagnostico = 0, diagnostico_mayor5 = 0;
  real max_error_diagnostico = 0.0;

  int n_exterior = 0, exterior_mayor5 = 0;
  real max_error_exterior = 0.0, max_abs_exterior = 0.0;

  int n_aleatorias_precision = 0, aleatorias_cero = 0, aleatorias_mayor5 = 0;
  real max_error_aleatorio = 0.0, max_abs_aleatorio = 0.0;

  int x_cobertura, y_cobertura, test_cobertura;
  accion_t accion_cobertura;
  int fase_cobertura, separacion;

  int fichero;

  transaction tabla_precision[$];
  transaction tabla_exterior[$];
  transaction tabla_aleatoria[$];

  covergroup cg_aritmetica;
    option.per_instance = 1;

    cp_x: coverpoint x_cobertura {
      bins negativo_exterior = {[X_MIN:TRABAJO_MIN-1]};
      bins negativo_trabajo = {[TRABAJO_MIN:-130]};
      bins cerca_cero = {[-129:-1], [1:129]};
      bins cero = {0};
      bins positivo_trabajo = {[130:TRABAJO_MAX]};
      bins positivo_exterior = {[TRABAJO_MAX+1:X_MAX]};
    }

    cp_y: coverpoint y_cobertura {
      bins negativo = {[-32768:-1]};
      bins cero = {0};
      bins positivo = {[1:32767]};
    }

    cp_test: coverpoint test_cobertura {
      bins prueba[] = {[1:N_TESTS]};
    }

    cp_fronteras_exteriores: coverpoint x_cobertura iff (test_cobertura == 8) {
      bins extremo_negativo = {X_MIN};
      bins junto_limite_negativo = {TRABAJO_MIN-1};
      bins junto_limite_positivo = {TRABAJO_MAX+1};
      bins extremo_positivo = {X_MAX};
    }
  endgroup

  covergroup cg_protocolo;
    option.per_instance = 1;

    cp_accion: coverpoint accion_cobertura {
      bins captura = {CAPTURA};
      bins ignorada = {IGNORADA};
      bins resultado = {RESULTADO};
      bins reset = {REINICIO};
    }

    cp_fase_ocupada: coverpoint fase_cobertura iff (accion_cobertura == IGNORADA) {
      bins c1 = {1};
      bins c6 = {6};
      bins c12 = {12};
    }

    cp_reset: coverpoint fase_cobertura iff (accion_cobertura == REINICIO) {
      bins libre = {0};
      bins c1 = {1};
      bins c6 = {6};
      bins c12 = {12};
    }

    cp_ritmo: coverpoint separacion iff (accion_cobertura == CAPTURA && separacion > 0) {
      bins minimo = {14};
      bins con_pausa = {[15:1000000]};
    }
  endgroup

  function real tanh_ref(real x);
    return $tanh(x);
  endfunction

  function real absoluto(real x);
    return (x < 0.0) ? -x : x;
  endfunction

  function int modelo_entero(input logic signed [15:0] x);
    longint signed potencia, producto, termino, acumulado;
    int coef;

    potencia = longint'(x) >>> (14 - FRAC_AUX);

    acumulado = potencia <<< (14 - FRAC_AUX);

    for (int n = 2; n <= 7; n++) begin
      producto = potencia * longint'(x);

      potencia = producto >>> 14;

      if (n == 3 || n == 5 || n == 7) begin
        case (n)
          3: coef = -43;
          5: coef = 17;
          7: coef = -7;
          default: coef = 0;
        endcase

        termino = (potencia * coef) >>> 7;

        acumulado += termino <<< (14 - FRAC_AUX);
      end
    end
    return int'(acumulado);
  endfunction

  function void registrar_protocolo(accion_t accion, int fase, int intervalo = 0);
    accion_cobertura = accion;
    fase_cobertura = fase;
    separacion = intervalo;
    cg_protocolo.sample();
  endfunction

  function void imprimir_cobertura();
    $display("cg_aritmetica=%0.2f %%", cg_aritmetica.get_inst_coverage());
    $display("cg_protocolo=%0.2f %%", cg_protocolo.get_inst_coverage());
  endfunction

  function new(mailbox #(transaction) recibidos);
    this.recibidos = recibidos;
    cg_aritmetica = new();
    cg_protocolo = new();
    fichero = $fopen("resultados.csv", "w");
    if (!fichero) $fatal(1, "No se puede crear resultados.csv");
    $fdisplay(fichero, "test,grados,x_codigo,y_codigo,modelo,excel,diferencia_excel,error_abs,error_rel,ambito,criterio");
  endfunction

  task run();
    transaction tr;
    forever begin
      recibidos.get(tr);
      comprobar(tr);
    end
  endtask

  function void comprobar(transaction tr);
    int esperado;
    real ref_y, error_abs, error_rel;
    bit trabajo;
    string rel_texto, porcentaje_texto, excel_texto, diferencia_texto, criterio;
    muestras[tr.test_id]++;
    esperado = modelo_entero(tr.x);
    informe::comprobar(tr.test_id, !$isunknown(tr.y) && int'(tr.y) == esperado,
      $sformatf("modelo entero: X=%0d Y=%0d esperado=%0d", tr.x, tr.y, esperado));
    ref_y = tanh_ref(tr.x_real());
    error_abs = absoluto(tr.y_real() - ref_y);
    error_rel = (tr.x == 0) ? 0.0 : error_abs/absoluto(ref_y);
    trabajo = int'(tr.x) >= TRABAJO_MIN && int'(tr.x) <= TRABAJO_MAX;

    rel_texto = (tr.x == 0) ? "NA" : $sformatf("%0.10f", error_rel);
    porcentaje_texto = (tr.x == 0) ? "NO DEF." : $sformatf("%0.6f", 100.0*error_rel);
    excel_texto = "NA";
    diferencia_texto = "NA";
    if (tr.x == 0)
      informe::comprobar(tr.test_id, tr.y === 16'sd0, "X=0 debe producir Y=0");

    if (tr.test_id == 3) begin
      n_diagnostico++;
      if (error_rel > max_error_diagnostico) max_error_diagnostico = error_rel;
      if (tr.x != 0 && error_rel >= LIMITE_ERROR) diagnostico_mayor5++;
    end

    if (tr.test_id == 1) comprobar_precision(tr, error_rel, trabajo, porcentaje_texto);
    if (tr.test_id == 2) comprobar_excel(tr, excel_texto, diferencia_texto);
    if (tr.test_id == 8) comprobar_exterior(tr, error_abs, error_rel, trabajo);
    if (tr.test_id == 9) comprobar_aleatoria(tr, error_abs, error_rel, trabajo);

    case (tr.test_id)
      1: criterio = "precision_paso2";
      2: criterio = "excel_estricto";
      3: criterio = "modelo_y_caracterizacion";
      8: criterio = "modelo_y_caracterizacion_exterior";
      9: criterio = "precision_aleatoria";
      default: criterio = "modelo_y_protocolo";
    endcase
    $fdisplay(fichero, "%0d,%0d,%0d,%0d,%0d,%s,%s,%0.10f,%s,%s,%s",
      tr.test_id, tr.etiqueta_grados, tr.x, tr.y, esperado, excel_texto,
      diferencia_texto, error_abs, rel_texto, trabajo ? "trabajo" : "exterior", criterio);
    x_cobertura = int'(tr.x);
    y_cobertura = int'(tr.y);
    test_cobertura = tr.test_id;
    cg_aritmetica.sample();
  endfunction

  function void comprobar_precision(transaction tr, real error_rel,
                                    bit trabajo, string porcentaje_texto);
    tabla_precision.push_back(tr);
    if (trabajo) begin
      dentro++;
      if (error_rel > max_error_dentro) max_error_dentro = error_rel;
      if (tr.x != 0)
        informe::comprobar(1, error_rel < LIMITE_ERROR,
          $sformatf("precision: X=%0d error=%0.6f %%", tr.x, 100.0*error_rel), 0);
    end else begin
      fuera++;
      if (error_rel > max_error_fuera) max_error_fuera = error_rel;
      if (error_rel >= LIMITE_ERROR) fuera_mayor5++;
    end
    $display("[TEST 01] grados=%0d X=%0d Y=%0d error=%s %% %s",
      tr.etiqueta_grados, tr.x, tr.y, porcentaje_texto, trabajo ? "trabajo" : "caracterizacion");
  endfunction

  function void comprobar_excel(transaction tr, inout string excel_texto,
                                inout string diferencia_texto);
    int diferencia;
    informe::comprobar(2, excel.exists(int'(tr.x)) != 0, "entrada sin vector Excel");
    if (excel.exists(int'(tr.x))) begin
      diferencia = int'(tr.y) - excel[int'(tr.x)];
      if (diferencia != 0) diferentes_excel++;
      informe::comprobar(2, diferencia == 0,
        $sformatf("Excel estricto: X=%0d Y=%0d Excel=%0d diferencia=%0d",
          tr.x, tr.y, excel[int'(tr.x)], diferencia), 0);
      excel_texto = $sformatf("%0d", excel[int'(tr.x)]);
      diferencia_texto = $sformatf("%0d", diferencia);
    end
  endfunction

  function void comprobar_exterior(transaction tr, real error_abs, real error_rel, bit trabajo);
    tabla_exterior.push_back(tr);
    n_exterior++;

    informe::comprobar(8, !trabajo && int'(tr.x) >= X_MIN && int'(tr.x) <= X_MAX,
      $sformatf("entrada exterior fuera del ambito previsto: X=%0d", tr.x));

    if (error_rel >= LIMITE_ERROR) exterior_mayor5++;
    if (error_rel > max_error_exterior) max_error_exterior = error_rel;
    if (error_abs > max_abs_exterior) max_abs_exterior = error_abs;
  endfunction

  function void comprobar_aleatoria(transaction tr, real error_abs, real error_rel, bit trabajo);
    tabla_aleatoria.push_back(tr);
    n_aleatorias_precision++;

    informe::comprobar(9, trabajo, $sformatf("aleatoria fuera del rango de trabajo: X=%0d", tr.x));
    if (error_abs > max_abs_aleatorio) max_abs_aleatorio = error_abs;

    if (tr.x == 0) begin
      aleatorias_cero++;
    end else begin
      if (error_rel > max_error_aleatorio) max_error_aleatorio = error_rel;
      if (error_rel >= LIMITE_ERROR) aleatorias_mayor5++;

      informe::comprobar(9, error_rel < LIMITE_ERROR,
        $sformatf("precision aleatoria: X=%0d error=%0.6f %%", tr.x, 100.0*error_rel), 0);
    end
  endfunction

  function void linea_tabla(int fd, string texto);
    $display("%s", texto);
    if (fd != 0) $fdisplay(fd, "%s", texto);
  endfunction

  function void imprimir_tabla_precision();
    int fd, evaluables, fuera_umbral, ceros;
    transaction tr;
    transaction incumplimientos[$];
    real referencia, error_abs, error_rel;
    string porcentaje, estado;
    string borde = "+-----+----------+----------+------------+------------+----------+--------+";
    evaluables = 0;
    fuera_umbral = 0;
    ceros = 0;
    fd = $fopen("tabla_precision.txt", "w");
    if (!fd) $fatal(1, "No se puede crear tabla_precision.txt");
    linea_tabla(fd, "");
    linea_tabla(fd, $sformatf("TEST 01 - Error por angulo (umbral %0.0f %%)", 100.0*LIMITE_ERROR));
    linea_tabla(fd, "");
    linea_tabla(fd, borde);
    linea_tabla(fd, "|  #  |  x (rad) |  x (deg) |   Y DUT    | tanh(x)    | error %  | estado |");
    linea_tabla(fd, borde);
    foreach (tabla_precision[i]) begin
      tr = tabla_precision[i];
      referencia = tanh_ref(tr.x_real());
      error_abs = absoluto(tr.y_real() - referencia);
      if (tr.x == 0) begin
        ceros++;
        porcentaje = "NO DEF.";
        estado = (tr.y === 16'sd0) ? "OK" : "FALLA";
      end else begin
        evaluables++;
        error_rel = error_abs/absoluto(referencia);
        porcentaje = $sformatf("%0.3f", 100.0*error_rel);
        estado = (!$isunknown(tr.y) && int'(tr.y) == modelo_entero(tr.x) &&
                  error_rel < LIMITE_ERROR) ? "OK" : "FALLA";
        if (error_rel >= LIMITE_ERROR) begin
          fuera_umbral++;
          incumplimientos.push_back(tr);
        end
      end
      linea_tabla(fd, $sformatf("| %3d | %8.4f | %8.2f | %10.6f | %10.6f | %8s | %6s |",
        i, tr.x_real(), real'(tr.etiqueta_grados), tr.y_real(),
        referencia, porcentaje, estado));
    end
    linea_tabla(fd, borde);
    linea_tabla(fd, $sformatf("%0d de %0d angulos evaluables alcanzan o superan el %0.0f %%:",
      fuera_umbral, evaluables, 100.0*LIMITE_ERROR));
    foreach (incumplimientos[i]) begin
      tr = incumplimientos[i];
      referencia = tanh_ref(tr.x_real());
      error_rel = absoluto(tr.y_real()-referencia)/absoluto(referencia);
      linea_tabla(fd, $sformatf("  -> x = %8.4f rad (%7.2f grados): error = %0.2f %%",
        tr.x_real(), real'(tr.etiqueta_grados), 100.0*error_rel));
    end
    if (ceros > 0) begin
      linea_tabla(fd, "");
      linea_tabla(fd, "  NO DEF.: en 0 grados el error relativo no esta definido, porque se divide entre tanh(0)=0.");
      linea_tabla(fd, "  Si Y=0, el cociente seria 0/0. El estado de esa fila indica si se cumple Y=0.");
    end
    linea_tabla(fd, $sformatf("Filas observadas: %0d; paso: %0d grados; casos con denominador cero: %0d.",
      tabla_precision.size(), PASO_GRADOS, ceros));
    $fclose(fd);
  endfunction

  function void imprimir_tabla_adicional(int id, string nombre_archivo);
    int fd, evaluables, ceros, mayores5;
    transaction datos[$];
    transaction tr;
    real referencia, error_abs, error_rel, max_abs, max_rel;
    bit modelo_correcto, ambito_correcto;
    string porcentaje, estado;

    if (id == 8) datos = tabla_exterior;
    else if (id == 9) datos = tabla_aleatoria;
    else $fatal(1, "La tabla adicional solo admite los Test 08 y 09");

    evaluables = 0;
    ceros = 0;
    mayores5 = 0;
    max_abs = 0.0;
    max_rel = 0.0;
    fd = $fopen(nombre_archivo, "w");
    if (!fd) $fatal(1, "No se puede crear %s", nombre_archivo);

    linea_tabla(fd, "");
    linea_tabla(fd, $sformatf("TEST %02d - %s", id, descripcion_test(id)));
    if (id == 8)
      linea_tabla(fd, "El porcentaje exterior es informativo. Se exige el modelo entero y el protocolo, sin imponer el 5 %.");
    else
      linea_tabla(fd, $sformatf("Se exige error relativo menor del %0.0f %% en las muestras no nulas. En X=0 se exige Y=0.",
        100.0*LIMITE_ERROR));
    linea_tabla(fd, " # | X codigo | X rad | X grados | Y DUT | tanh(X) | error absoluto | error % | estado");

    foreach (datos[i]) begin
      tr = datos[i];
      referencia = tanh_ref(tr.x_real());
      error_abs = absoluto(tr.y_real()-referencia);
      error_rel = 0.0;

      if (id == 8)
        ambito_correcto = int'(tr.x) >= X_MIN && int'(tr.x) <= X_MAX &&
                         (int'(tr.x) < TRABAJO_MIN || int'(tr.x) > TRABAJO_MAX);
      else
        ambito_correcto = int'(tr.x) >= TRABAJO_MIN && int'(tr.x) <= TRABAJO_MAX;
      modelo_correcto = !$isunknown(tr.y) && int'(tr.y) == modelo_entero(tr.x);

      if (tr.x == 0) begin
        ceros++;
        porcentaje = "NO DEF.";
        estado = (ambito_correcto && tr.y === 16'sd0) ? "OK" : "FALLA";
      end else begin
        evaluables++;
        error_rel = error_abs/absoluto(referencia);
        porcentaje = $sformatf("%0.6f", 100.0*error_rel);
        if (error_rel >= LIMITE_ERROR) mayores5++;
        if (error_rel > max_rel) max_rel = error_rel;

        estado = (ambito_correcto && modelo_correcto && (id == 8 || error_rel < LIMITE_ERROR)) ? "OK" : "FALLA";
      end
      if (error_abs > max_abs) max_abs = error_abs;

      linea_tabla(fd, $sformatf("%0d | %0d | %0.10f | %0.6f | %0.10f | %0.10f | %0.10f | %s | %s",
        i, tr.x, tr.x_real(), tr.x_real()*180.0/PI, tr.y_real(), referencia, error_abs, porcentaje, estado));
    end

    linea_tabla(fd, $sformatf("Muestras=%0d; evaluables=%0d; ceros=%0d; error >=%0.0f %%: %0d.",
      datos.size(), evaluables, ceros, 100.0*LIMITE_ERROR, mayores5));
    if (evaluables > 0)
      linea_tabla(fd, $sformatf("Muestras con error >=%0.0f %%: %0.6f %% de las evaluables; maximo relativo=%0.6f %%.",
        100.0*LIMITE_ERROR, 100.0*real'(mayores5)/real'(evaluables), 100.0*max_rel));
    linea_tabla(fd, $sformatf("Maximo error absoluto=%0.10f.", max_abs));
    if (ceros > 0)
      linea_tabla(fd, "NO DEF.: en X=0 el error relativo seria 0/0. Esa fila se comprueba exigiendo Y=0.");
    $fclose(fd);
  endfunction
endclass
