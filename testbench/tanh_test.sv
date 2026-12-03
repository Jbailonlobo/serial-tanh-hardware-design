// 1 ns es la unidad de tiempo: un #1 sin unidad significa esperar 1 ns.
// 1 ps es la precision con la que el simulador representa esos tiempos.
`timescale 1ns/1ps

// Este archivo organiza el banco de pruebas: crea los componentes, aplica las nueve pruebas y genera el informe final. El driver aplica los estimulos, el monitor
// observa el protocolo y el scoreboard comprueba los resultados y registra la cobertura.
// Aqui tambien definimos las aserciones son comprobaciones que avisan si fallan el tiempo de respuesta, las salidas, el reset o los limites numericos.
// program declara el bloque de pruebas, su codigo se ejecuta despues de las actualizaciones del circuito (DUT) en ese instante, ese orden se llama region reactiva,
// no supone esperar otro ciclo de reloj.
// Automatic hace que, por defecto, cada llamada a una tarea o funcion tenga sus propios argumentos y variables locales.
// TIMEOUT limita la duracion total de la simulacion, 2 ms por defecto. Un proceso espera ese tiempo y, si las pruebas no han terminado, $fatal detiene la simulacion.
// Si aumentamos mucho el numero de aleatorias o el periodo, debemos aumentar tambien el TIMEOUT del tb_top, que lo pasa a este program.

program automatic tanh_test #(parameter time TIMEOUT = 2ms)(
  // Interfaz que permite acceder al reloj, al reset, a las entradas y a las salidas del circuito.
  tanh_if vif,
  // Condiciones conectadas por tb_top para comprobar si los resultados internos caben antes de guardarlos.
  // Revisar indica cuando corresponde comprobar el dato y en_rango indica si se puede representar con los bits disponibles.
  input logic revisar_aux, aux_en_rango,
  input logic revisar_salida, salida_en_rango
);
  // Importamos las constantes, funciones y clases declaradas en el package.
  import tanh_pkg::*;

  // Referencias a los tres componentes del entorno. Los objetos se crean en el initial del final del archivo.
  driver drv;
  monitor mon;
  scoreboard sb;

  // Buzon que comunica el monitor con el scoreboard, solo permite intercambiar objetos de tipo transaction.
  mailbox #(transaction) mb;

  // Este contador pertenece al banco de pruebas y cuenta los ciclos de cada operacion. fase = 0: esperamos que el circuito este libre para aceptar un dato.
  // Desde fase = 1 vamos aumentando hasta LATENCIA: esperamos que el circuito este calculando.
  int fase = 0;

  // Valor que deberia tener DataValid segun nuestra cuenta de ciclos: 0 si aun no toca entregar el resultado y 1 cuando toca entregarlo.  
  bit salida_esperada = 0;

  // Un contador de fallos de asercion por test. Los indices van de 1 a N_TESTS, que vale 9, y todos comienzan en cero.
  int errores_asercion [1:N_TESTS] = '{default:0};


  // Al comenzar, revisamos FRAC_AUX y activamos un tiempo maximo para completar las pruebas.
  initial begin
    // FRAC_AUX debe valer entre 7 y 14, ya que en esta arquitectura permitimos entre 7 y 14 bits fraccionarios para los registros Aux_D y Temp. 
    if (FRAC_AUX < 7 || FRAC_AUX > 14)
      $fatal(1, "FRAC_AUX debe estar entre 7 y 14");
    // Mientras las pruebas se ejecutan, este bloque espera el tiempo indicado por TIMEOUT. Si las pruebas terminan antes, la simulacion finaliza sin llegar al error de abajo.
    // Si pasa el tiempo, detenemos la simulacion y avisamos de que las pruebas no han terminado.
    #TIMEOUT;
    $fatal(1, "El banco no finaliza en %0t", TIMEOUT);
  end



  // initial inicia el proceso una vez y forever lo repite durante toda la simulacion. En cada repeticion, el proceso espera al evento indicado por @.
  // Al estar dentro de un program, este codigo se ejecuta despues de las actualizaciones del circuito. Las aserciones concurrentes, en cambio,
  // toman como referencia los valores anteriores a esas actualizaciones.
  initial forever begin

    // Esperamos hasta que suba el reloj o ResetN baje a 0, por lo tanto, que este activo.
    @(posedge vif.Clk or negedge vif.ResetN);

    if (!vif.ResetN) begin
      // Si hay reset, borramos la cuenta de ciclos y dejamos de esperar un resultado.
      fase = 0;
      salida_esperada = 0;

    end else begin
      // Si hemos llegado a latencia, en este flanco deberia aparecer el resultado. En ese caso ponemos salida_esperada a 1, sino, a 0.
      // Lo comprobamos antes de cambiar fase.
      salida_esperada = (fase == LATENCIA);

      // Si estamos contando los ciclos de una operacion: si hemos llegado al final, volvemos a 0 y si todavia no hemos terminado, sumamos 1.
      if (fase != 0)
        fase = (fase == LATENCIA) ? 0 : fase + 1;

      // Si estabamos libres y EnaData vale 1, comienza una nueva operacion y ponemos fase a 1 para empezar la cuenta.
      else if (vif.EnaData)
        fase = 1;
    end
  end


  // Registra un fallo de asercion en el test activo y lo comunica al simulador con un mensaje explica que condicion ha fallado.
  function automatic void fallo_asercion(string mensaje);
    // Vif.test_id identifica la prueba actual y se incrementa su contador en uno.
    errores_asercion[vif.test_id]++; $error("[TEST %02d][ASERCION] %s", vif.test_id, mensaje);
  endfunction


  // Estas comprobaciones revisan las señales en cada subida del reloj y durante el reset se cancelan las comprobaciones en curso.
  // Si alguna falla, fallo_asercion cuenta el error y muestra un mensaje.
  // Las aserciones leen las señales antes de que el circuito las actualice. Por eso ven en CICLO14 el resultado que el circuito entrega en CICLO13.
  // El monitor lo lee 1 ns despues del flanco de CICLO13 y comprueba los 13 ciclos de espera.

  // Al aceptar una entrada (fase=0 y EnaData=1), empezamos a comprobar: en las siguientes 13 subidas, DataValid debe valer 0 y en la subida siguiente, DataValid debe valer 1.
  // Asi detectamos si el resultado llega antes o despues de lo esperado. |=> empieza a comprobar desde la siguiente subida del reloj y [*LATENCIA] repite la comprobacion durante LATENCIA subidas consecutivas.
  // El ##1 espera una subida mas antes de comprobar lo siguiente.

  A_latencia: assert property (@(posedge vif.Clk) disable iff (!vif.ResetN)
    (fase == 0 && vif.EnaData) |=> (!vif.DataValid)[*LATENCIA] ##1 vif.DataValid)
    else fallo_asercion("latencia incorrecta o resultado anticipado");

  // Si DataValid vale 1 en una muestra, en la siguiente debe valer 0. Asi comprobamos que el pulso dura un solo ciclo.
  A_pulso: assert property (@(posedge vif.Clk) disable iff (!vif.ResetN)
    vif.DataValid |=> !vif.DataValid)
    else fallo_asercion("DataValid dura mas de un ciclo");

  // Comparamos el DataValid del circuito con el valor que esperamos segun la cuenta de ciclos. Si esperamos un resultado, DataValid debe valer 1, si no, 0.
  // Si no coinciden, falta un resultado o aparece uno cuando no corresponde.  
  A_protocolo: assert property (@(posedge vif.Clk) disable iff (!vif.ResetN)
    vif.DataValid == salida_esperada)
    else fallo_asercion("resultado ausente o sin peticion aceptada");

  // Si en la subida anterior el reset estaba desactivado y ahora DataValid vale 0, Y debe tener el mismo valor que en la subida anterior.
  // $past(vif.ResetN) consulta el valor de ResetN en la subida anterior, $stable(vif.Y) comprueba que Y conserva el valor de la subida anterior. Esto debe cumplirse 
  // en esta misma subida del reloj, sin esperar a la siguiente.
  A_salida_estable: assert property (@(posedge vif.Clk) disable iff (!vif.ResetN)
    ($past(vif.ResetN) && !vif.DataValid) |-> $stable(vif.Y))
    else fallo_asercion("Y cambia sin DataValid");

  // Comprobamos que todos los bits de Y y DataValid sean 0 o 1 cuando no hay reset.
  // {vif.Y, vif.DataValid} junta ambas señales para revisarlas a la vez y !$isunknown exige que no haya X o Z.
  A_sin_desconocidos: assert property (@(posedge vif.Clk) disable iff (!vif.ResetN)
    !$isunknown({vif.Y, vif.DataValid}))
    else fallo_asercion("salidas con X o Z");

  // Antes de guardar un resultado en Aux_D, comprobamos que cabe en el registro. Con FRAC_AUX=8, Aux_D tiene formato Q6.8.
  // revisar_aux indica cuando hacer la comprobacion.
  // aux_en_rango indica si el resultado cabe.
  A_overflow_aux: assert property (@(posedge vif.Clk) disable iff (!vif.ResetN)
    revisar_aux |-> aux_en_rango)
    else fallo_asercion("overflow antes de guardar Aux_D en Q6.FRAC_AUX");

  // Si toca actualizar el acumulador Salida, la suma debe caber en Q2.14 antes de seleccionar sus 16 bits inferiores.
  // Si revisar_salida vale 1, exigimos salida_en_rango en ese mismo flanco. Asi detectamos un desbordamiento antes de recortar Suma.
  A_overflow_salida: assert property (@(posedge vif.Clk) disable iff (!vif.ResetN) revisar_salida |-> salida_en_rango)
    else fallo_asercion("overflow antes de guardar Salida en Q2.14");


  // Vigilamos el reset de forma asincrona: esta comprobacion se dispara al activarlo, sin esperar una subida del reloj.
  initial forever begin
    // Esperamos a que ResetN pase a cero.
    @(negedge vif.ResetN);
    // Dejamos 1 ns para que el DUT actualice sus salidas y despues comprobamos que Y y DataValid valen cero.
    #1ns;
    // Comprobamos que Y y DataValid valen exactamente cero. Si algun bit vale 1, X (desconocido) o Z (alta impedancia), avisamos del error.
    A_reset_asincrono: assert (vif.Y === 16'sd0 && vif.DataValid === 1'b0)
      else fallo_asercion("reset asincrono no inicializa las salidas");
  end


  // Usamos esta funcion para mostrar los resultados de las pruebas en la consola y guardarlos tambien en el informe para consultarlos despues.
  // fd es el numero que identifica el archivo del informe y texto es el mensaje.
  function automatic void linea_informe(int fd, string texto);
    // $display muestra el mensaje en la consola.
    // "%s" indica que lo que mostramos es un texto.
    $display("%s", texto);
    // Si fd es distinto de 0, el archivo se ha abierto correctamente y $fdisplay escribe el mismo mensaje en el archivo del informe.
    if (fd != 0) $fdisplay(fd, "%s", texto);
  endfunction


  // Task declara una tarea que es un grupo de instrucciones que ejecutamos al llamarla, usamos esta tarea al empezar cada prueba para identificarla y escribir su numero y nombre en la cabecera del informe.
  task automatic iniciar(int id, string nombre);
    // Guardamos el numero de la prueba actual para asociar a ella los resultados y errores que aparezcan.
    vif.test_id = id;

    // Ponemos 999 que indica que aun no hemos asociado un angulo y al enviar un angulo se sustituye por sus grados.
    mon.etiqueta_grados = 999;
    // Llamamos a iniciar, definida en la clase informe, para registrar el comienzo de la prueba con su numero y nombre.
    informe::iniciar(id, nombre);
  endtask


  // Usamos esta tarea para comprobar que han llegado todos los resultados esperados.
  // antes guarda cuantos resultados habian llegado antes de enviar los datos de esta comprobacion y esperado es la cantidad de resultados nuevos que deberian llegar.
  task automatic contar(int id, int antes, int esperado);
    // Restamos los contadores para no incluir las respuestas de pruebas anteriores y $sformatf construye el mensaje con los valores obtenidos.
    informe::comprobar(id, mon.resultados - antes == esperado,
      $sformatf("resultados=%0d esperados=%0d", mon.resultados-antes, esperado));
  endtask


  // Reiniciamos el circuito antes de empezar a enviar datos. Registramos esta comprobacion dentro de Test 07, dedicado al reset asincrono.  
  task automatic reset_inicial();
    // Indicamos que empieza la prueba 7 y escribimos su nombre.
    iniciar(7, "Reset inicial asincrono");
    // Esperamos 1 ns para que los procesos del monitor ya esten escuchando antes del flanco de reset.
    // Tambien lo activamos entre flancos del reloj, de modo que el DUT debe responder sin esperar a una subida.
    #1ns;
    vif.ResetN = 0;

    // Dejamos 2 ns al circuito para responder al reset.
    #2ns;
    // Esperamos dos bajadas del reloj manteniendo el reset activado con repeat (2) repite dos veces la espera indicada por @.
    repeat (2) @(negedge vif.Clk);

    // Desde la segunda bajada, esperamos 7 ns y desactivamos el reset.
    #7ns;
    vif.ResetN = 1;
    // El driver espera una subida del reloj y 2 ns adicionales antes de continuar con las pruebas.
    drv.esperar(1);
  endtask


  // Usamos esta tarea para enviar al circuito un angulo indicado en grados.
  task automatic enviar_angulo(int grados);
    // Guardamos los grados para identificar a que angulo pertenece el resultado.
    // Esta etiqueta sirve para el informe, no se envia al circuito.
    mon.etiqueta_grados = grados;
    // codigo_grados convierte los grados a radianes y los representa en Q2.14 y drv.enviar envia ese dato y espera los ciclos previstos para el calculo.
    drv.enviar(codigo_grados(grados));
  endtask


  // Enviamos varios angulos para probar todo el intervalo de trabajo. Se realiza con un paso de 2°.
  task automatic barrido_angular();
    // Empezamos en GRADOS_MIN y sumamos PASO_GRADOS en cada repeticion y seguimos mientras el angulo sea menor o igual que GRADOS_MAX.
    for (int grados = GRADOS_MIN; grados <= GRADOS_MAX; grados += PASO_GRADOS)
      enviar_angulo(grados);
  endtask


  // Esta prueba comprueba la precision del circuito entre -60 y 60 grados. El scoreboard compara cada resultado con tanh(x) donde el error relativo debe ser menor del 5 %.
  task automatic test01();
    int n0;
    // Registramos el comienzo del Test 01 y escribimos su descripcion y $sformatf sustituye cada %0d por el numero correspondiente.
    iniciar(1, $sformatf("%0d muestras -60 a +60 grados, paso %0d; error menor del 5 por ciento", N_MUESTRAS_PRECISION, PASO_GRADOS));
    // Guardamos el contador inicial, realizamos el barrido y comprobamos que ha llegado una respuesta por entrada.
    n0 = mon.resultados;
    // Enviamos todos los angulos, uno por uno.
    barrido_angular();
    // Comprobamos que ha llegado un resultado por cada entrada enviada. n0 permite contar solo los resultados nuevos de esta prueba.
    contar(1, n0, N_MUESTRAS_PRECISION);

    // Llamamos a la funcion comprobar de la clase informe para verificar que todas las muestras del Test 01 estan dentro del intervalo de -60 a 60 grados.
    // La funcion registra si la comprobacion pasa o falla.
    // sb.dentro cuenta las muestras que estan dentro que deberian ser todas y sb.fuera cuenta las que estan fuera que deberia ser 0.
    informe::comprobar(1, sb.dentro == N_MUESTRAS_PRECISION && sb.fuera == 0, $sformatf("el barrido debe contener %0d muestras de trabajo y ninguna exterior", N_MUESTRAS_PRECISION));

    // Mostramos el mayor error relativo observado dentro del intervalo y lo expresamos tambine en porcentaje.
    $display("[TEST 01] paso=%0d grados, muestras=%0d, max_error=%0.6f %%",
      PASO_GRADOS, sb.dentro, 100.0*sb.max_error_dentro);
  endtask


  task automatic test02();
    int fd, grados, x, y, leidos, n0;
    string linea, ruta;
    iniciar(2, "25 muestras del Excel: igualdad EXACTA de codigos");
    n0 = mon.resultados;
    leidos = 0;

    if ($value$plusargs("EXCEL=%s", ruta)) begin
      fd = $fopen(ruta, "r");
      if (!fd) begin
        informe::comprobar(2, 0,
          {"ERROR DE CONFIGURACION: no se puede abrir +EXCEL=", ruta}, 0);
        $display("[TEST 02] Sin vectores externos: se marca FALLA y se continua con los demas tests.");
        return;
      end

      while ($fgets(linea, fd)) begin
        if ($sscanf(linea, "%d %d %d", grados, x, y) != 3) continue;

        informe::comprobar(2, sb.excel.exists(x) == 0, "vector Excel duplicado", 0);
        sb.excel[x] = y;
        mon.etiqueta_grados = grados;
        leidos++;
        drv.enviar(16'(x));
      end
      $fclose(fd);
    end else begin
      $display("[TEST 02] Usando los 25 vectores originales del Excel incluidos en tanh_pkg.sv.");
      for (int i = 0; i < N_VECTORES_EXCEL; i++) begin
        x = EXCEL_X[i];
        sb.excel[x] = EXCEL_Y[i];
        mon.etiqueta_grados = EXCEL_GRADOS[i];
        leidos++;
        drv.enviar(16'(x));
      end
    end

    sb.filas_excel = leidos;
    informe::comprobar(2, leidos == 25, "el fichero debe contener 25 muestras");
    contar(2, n0, 25);
    $display("[TEST 02] %0d diferencias exactas; no se aplica tolerancia", sb.diferentes_excel);
  endtask


  task automatic test03();
    int dirigidos [19] = '{0, 1, -1, 2, -2, 63, -63, 64, -64, 65, -65,
                            127, -127, 128, -128, 129, -129, TRABAJO_MIN, TRABAJO_MAX};
    int n0, n_random, regresion;
    transaction aleatoria;
    iniciar(3, "Barrido cada 2 grados, fronteras, regresion cerca de cero y aleatorias");
    n0 = mon.resultados;
    barrido_angular();
    mon.etiqueta_grados = 999;
    foreach (dirigidos[i]) drv.enviar(16'(dirigidos[i]));

    if (!$value$plusargs("REGRESION_X=%d", regresion)) regresion = -775;
    for (int d = -1; d <= 1; d++) drv.enviar(16'(regresion+d));

    if (!$value$plusargs("N_RANDOM=%d", n_random)) n_random = N_ALEATORIAS;
    if (n_random < 0) $fatal(1, "N_RANDOM debe ser no negativo");

    aleatoria = new();
    aleatoria.srandom(SEMILLA);
    repeat (n_random) begin
      if (!aleatoria.randomize()) $fatal(1, "Fallo en randomize de transaction");
      drv.enviar(aleatoria.x);
    end

    contar(3, n0, N_MUESTRAS_PRECISION+22+n_random);
    $display("[TEST 03] caracterizacion: %0d muestras, %0d con error >=5%%, max=%0.6f %%",
      sb.n_diagnostico, sb.diagnostico_mayor5, 100.0*sb.max_error_diagnostico);
    $display("[TEST 03] barrido: paso=%0d grados; extras: cuantificacion, regresion y aleatorias.", PASO_GRADOS);
    $display("[TEST 03] se exige el modelo entero; el error matematico se registra como caracterizacion.");
  endtask


  task automatic test04();
    int n0;
    iniciar(4, "Barrido cada 2 grados sin EnaData y despues con EnaData");
    n0 = mon.resultados;
    for (int grados = GRADOS_MIN; grados <= GRADOS_MAX; grados += PASO_GRADOS) begin
      drv.cambiar_sin_habilitar(codigo_grados(grados));
      drv.esperar(1);
    end
    contar(4, n0, 0);

    barrido_angular();
    contar(4, n0, N_MUESTRAS_PRECISION);
    informe::comprobar(4, sb.muestras[4] == N_MUESTRAS_PRECISION,
      "faltan resultados del barrido habilitado");
  endtask


  task automatic test05();
    int fases [3] = '{1, 6, 12};
    int n0, ign0;
    logic signed [15:0] entrada_b;
    iniciar(5, "Barrido cada 2 grados; ignorar B en ciclos 1, 6 y 12");
    for (int grados = GRADOS_MIN; grados <= GRADOS_MAX; grados += PASO_GRADOS) begin
      entrada_b = codigo_grados((grados == 0) ? PASO_GRADOS : -grados);
      foreach (fases[i]) begin
        n0 = mon.resultados;
        ign0 = mon.ignoradas;
        mon.etiqueta_grados = grados;
        drv.capturar(codigo_grados(grados));
        if (fases[i] > 1) begin
          drv.desactivar();
          vif.X = entrada_b;
          drv.esperar(fases[i]-1);
        end
        drv.capturar(entrada_b);
        drv.desactivar();
        drv.esperar(2*LATENCIA+3-fases[i]);
        contar(5, n0, 1);
        informe::comprobar(5, mon.ignoradas-ign0 == 1,
          $sformatf("angulo %0d: peticion en ciclo %0d no registrada como ignorada",
            grados, fases[i]));
      end
    end
  endtask


  task automatic test06();
    int n0, c0;
    iniciar(6, "Barrido cada 2 grados con latencia 13 y capturas cada 14 periodos");
    n0 = mon.resultados;
    c0 = mon.capturas;
    mon.ultimo_ciclo_captura = -1;
    barrido_angular();
    contar(6, n0, N_MUESTRAS_PRECISION);
    informe::comprobar(6, mon.capturas-c0 == N_MUESTRAS_PRECISION,
      "se ha perdido una captura al ritmo maximo");
    drv.esperar(2);
  endtask


  task automatic test07();
    int fases [3] = '{1, 6, 12};
    int n0, canceladas0;
    iniciar(7, "Barrido cada 2 grados; reset en C1/C6/C12 y recuperacion");
    for (int grados = GRADOS_MIN; grados <= GRADOS_MAX; grados += PASO_GRADOS) begin
      foreach (fases[i]) begin
        n0 = mon.resultados;
        canceladas0 = mon.canceladas;
        mon.etiqueta_grados = grados;
        drv.capturar(codigo_grados(grados));
        drv.desactivar();
        drv.esperar(fases[i]);
        drv.reset_asincrono();
        drv.esperar(LATENCIA+2);
        contar(7, n0, 0);

        enviar_angulo(-grados);
        contar(7, n0, 1);
        informe::comprobar(7, mon.canceladas-canceladas0 == 1,
          $sformatf("angulo %0d: reset en ciclo %0d no cancela una operacion",
            grados, fases[i]));
      end
    end
  endtask


  task automatic test08();
    int n0;
    iniciar(8, "Barrido exterior hasta +/-90 grados y codigos junto a los limites de trabajo");
    n0 = mon.resultados;

    for (int grados = GRADOS_DOMINIO_MIN; grados < GRADOS_MIN; grados += PASO_GRADOS)
      enviar_angulo(grados);

    for (int grados = GRADOS_MAX+PASO_GRADOS; grados <= GRADOS_DOMINIO_MAX; grados += PASO_GRADOS)
      enviar_angulo(grados);

    mon.etiqueta_grados = 999;
    drv.enviar(16'(TRABAJO_MIN-1));
    drv.enviar(16'(TRABAJO_MAX+1));

    contar(8, n0, N_MUESTRAS_EXTERIOR);
    informe::comprobar(8, sb.n_exterior == N_MUESTRAS_EXTERIOR,
      "faltan muestras de la caracterizacion exterior");
    $display("[TEST 08] muestras=%0d; error >=%0.0f%%: %0d; max_rel=%0.6f %% ; max_abs=%0.10f",
      sb.n_exterior, 100.0*LIMITE_ERROR, sb.exterior_mayor5,
      100.0*sb.max_error_exterior, sb.max_abs_exterior);
    $display("[TEST 08] El error exterior se registra sin exigir que sea menor del 5 por ciento.");
  endtask


  task automatic test09();
    int n0, n_random;
    transaction aleatoria;

    if (!$value$plusargs("N_RANDOM_PRECISION=%d", n_random)) n_random = N_ALEATORIAS_PRECISION;
    if (n_random <= 0) $fatal(1, "N_RANDOM_PRECISION debe ser positivo");
    iniciar(9, $sformatf("Precision interior con %0d entradas aleatorias; semilla %0d", n_random, SEMILLA_PRECISION));
    n0 = mon.resultados;

    aleatoria = new();
    aleatoria.srandom(SEMILLA_PRECISION);
    repeat (n_random) begin
      if (!aleatoria.randomize() with { x >= TRABAJO_MIN; x <= TRABAJO_MAX; })
        $fatal(1, "Fallo en randomize de la precision interior");
      drv.enviar(aleatoria.x);
    end

    contar(9, n0, n_random);
    informe::comprobar(9, sb.n_aleatorias_precision == n_random,
      "faltan resultados de la precision aleatoria interior");
    $display("[TEST 09] muestras=%0d; ceros=%0d; error >=%0.0f%%: %0d; max_rel=%0.6f %% ; max_abs=%0.10f",
      sb.n_aleatorias_precision, sb.aleatorias_cero, 100.0*LIMITE_ERROR, sb.aleatorias_mayor5,
      100.0*sb.max_error_aleatorio, sb.max_abs_aleatorio);
  endtask


  task automatic finalizar();
    int fallos, fd, fd_texto;
    string estado_test;
    drv.esperar(3);

    informe::comprobar(7, mon.capturas == mon.resultados+mon.canceladas,
      "balance final: capturas != resultados + canceladas");
    informe::comprobar(7, mon.pendiente == null && mb.num() == 0,
      "quedan transacciones sin comprobar al finalizar");

    fallos = 0;
    fd_texto = $fopen("informe_final.txt", "w");
    informe::comprobar(7, fd_texto != 0, "No se puede crear informe_final.txt");
    fd = $fopen("resumen_tests.csv", "w");
    if (!fd) $fatal(1, "No se puede crear resumen_tests.csv");

    $fdisplay(fd, "test,comprobaciones,errores,errores_sva,resultado,descripcion");
    linea_informe(fd_texto, "");
    linea_informe(fd_texto, "INFORME FINAL DE LA VERIFICACION");
    linea_informe(fd_texto, "================================================================================================================");
    linea_informe(fd_texto, "Test | Comprob. | Errores | Aserc. | Resultado | Descripcion");
    linea_informe(fd_texto, "-----+---------+---------+--------+-----------+-----------------------------------------------------------------");

    for (int id = 1; id <= N_TESTS; id++) begin
      estado_test = (informe::pruebas[id] > 0 && informe::errores[id] == 0 &&
        errores_asercion[id] == 0) ? "PASA" : "FALLA";

      linea_informe(fd_texto, $sformatf(" %02d  | %7d | %7d | %6d | %-9s | %s",
        id, informe::pruebas[id], informe::errores[id], errores_asercion[id],
        estado_test, descripcion_test(id)));
      $fdisplay(fd, "%0d,%0d,%0d,%0d,%s,%s", id, informe::pruebas[id],
        informe::errores[id], errores_asercion[id], estado_test, descripcion_test(id));
      fallos += informe::errores[id] + errores_asercion[id];
    end
    linea_informe(fd_texto, "================================================================================================================");
    linea_informe(fd_texto, $sformatf("Errores totales (incluidas las aserciones): %0d", fallos));
    linea_informe(fd_texto, "Test 02: las diferencias con Excel se justifican por el distinto orden de los truncados.");
    linea_informe(fd_texto, "Test 01 y 09: un error alto cerca de cero registra una limitacion de precision de la arquitectura.");
    linea_informe(fd_texto, "Test 08: el porcentaje exterior es informativo y no causa FALLA por superar el 5 %.");
    if (fd_texto != 0) $fclose(fd_texto);

    sb.imprimir_tabla_precision();
    sb.imprimir_tabla_adicional(8, "tabla_exterior.txt");
    sb.imprimir_tabla_adicional(9, "tabla_precision_aleatoria.txt");
    sb.imprimir_cobertura();
    $display("capturas=%0d resultados=%0d ignoradas=%0d canceladas=%0d",
      mon.capturas, mon.resultados, mon.ignoradas, mon.canceladas);
    $fclose(fd);
    $fclose(sb.fichero);
    $display("FIN: %0d errores. El Test 02 detecta las diferencias reales con el Excel.", fallos);
    $display("Archivos: informe_final.txt, tabla_precision.txt, tabla_exterior.txt, tabla_precision_aleatoria.txt, resultados.csv y resumen_tests.csv.");

    vif.total_fallos = fallos;
    $finish;
  endtask


  initial begin
    mb = new();
    drv = new(vif);
    sb = new(mb);
    mon = new(vif, mb, sb);

    fork
      mon.run();
      mon.observar_reset();
      sb.run();
    join_none

    reset_inicial();
    test01(); test02(); test03(); test04(); test05(); test06(); test07(); test08(); test09();
    finalizar();
  end
endprogram
