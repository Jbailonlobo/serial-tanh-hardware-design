//============================================================================
// tanh_pkg.sv  -  Paquete de verificacion del circuito tanh (arquitectura serie)
//
//   Contiene:
//     - Parametros de la verificacion (un unico punto de configuracion)
//     - tb_report    : mensajes de depuracion y recuento de resultados por TestID
//     - Modelos de referencia:
//         modelo_serie() : modelo entero bit a bit de la arquitectura serie
//         modelo_excel() : reproduce los calculos de la hoja Excel
//     - Clases: tanh_transaction, tanh_driver, tanh_monitor, tanh_scoreboard
//
//   Orden de compilacion: tanh_pkg.sv -> tanh_if.sv -> tanh_serie.sv
//                         -> tanh_test.sv -> tb_top.sv
//============================================================================
`timescale 1ns/1ps

package tanh_pkg;

  // ------------------------------------------------------------------------
  // Parametros
  // ------------------------------------------------------------------------
  parameter int    N_TERMS   = 4;                // terminos de la serie
  parameter int    FW        = 14;               // bits fraccionarios de X, Y y datos internos
  parameter int    CF        = 7;                // bits fraccionarios de los coeficientes
  parameter int    YI        = 2;                // bits enteros de Y
  parameter int    LAT       = 4*N_TERMS - 3;    // ciclos de calculo (13)
  parameter real   T_CLK     = 50.0;             // 20 MHz
  parameter real   PI        = 3.14159265358979;
  parameter real   X_TRABAJO = 60.0*PI/180.0;    // rango de trabajo: +-60 grados
  parameter real   ERR_MAX   = 0.05;             // error relativo maximo (5 %)
  parameter int    EXCEL_TOL = 1;                // diferencia maxima con Excel (LSB)
  parameter int    N_RAND    = 100;              // transacciones aleatorias (Test 08)
  parameter int    SEMILLA   = 2026;
  parameter string EXCEL_FILE_DEF = "excel_muestras.txt";

  localparam real ESCALA = 2.0**FW;              // 16384

  // Codigos que delimitan el rango de trabajo (floor, como en la hoja Excel)
  localparam int X_TRAB_MAX = $rtoi($floor( X_TRABAJO*ESCALA));   //  17157
  localparam int X_TRAB_MIN = $rtoi($floor(-X_TRABAJO*ESCALA));   // -17158

  // ------------------------------------------------------------------------
  // tb_report: mensajes y recuento de comprobaciones por TestID
  // ------------------------------------------------------------------------
  class tb_report;
    static int    verbosity = 1;          // 0: solo errores, 1: normal, 2: detalle, 3: depuracion
    static int    cur_test  = 0;
    static string nombre [int];
    static int    n_chk  [int];
    static int    n_err  [int];
    static int    n_asert[int];
    static string nota   [int];

    static function void set_test(int id, string desc);
      cur_test   = id;
      nombre[id] = desc;
      if (!n_chk.exists(id))   n_chk[id]   = 0;
      if (!n_err.exists(id))   n_err[id]   = 0;
      if (!n_asert.exists(id)) n_asert[id] = 0;
      $display("");
      $display("==================================================================");
      $display("[%0t] TEST %02d : %s", $time, id, desc);
      $display("==================================================================");
    endfunction

    static function void info(string comp, string msg, int lvl = 1);
      if (lvl <= verbosity) $display("[%0t] [%-4s] %s", $time, comp, msg);
    endfunction

    // Registra una comprobacion del test 'id'
    static function void check(int id, bit ok, string comp, string msg);
      n_chk[id]++;
      if (!ok) begin
        n_err[id]++;
        $error("[%0t] [%-4s] TEST %02d FALLO: %s", $time, comp, id, msg);
      end else
        info(comp, {"OK  ", msg}, 2);
    endfunction

    static function void fallo_asercion(string nombre_as, string msg);
      n_chk[cur_test]++;
      n_err[cur_test]++;
      n_asert[cur_test]++;
      $error("[%0t] [ASR ] TEST %02d ASERCION %s: %s", $time, cur_test, nombre_as, msg);
    endfunction

    static function void anotar(int id, string msg);
      nota[id] = msg;
    endfunction

    static function int errores_totales();
      int t = 0;
      foreach (n_err[i]) t += n_err[i];
      return t;
    endfunction

    static function void informe_final();
      $display("");
      $display("==================================================================");
      $display(" INFORME FINAL DE LA VERIFICACION");
      $display("==================================================================");
      $display(" Test | Comprob. | Errores | Aserc. | Resultado | Descripcion");
      $display("------+----------+---------+--------+-----------+-----------------");
      foreach (nombre[id])
        $display("  %02d  | %8d | %7d | %6d |   %s   | %s", id, n_chk[id], n_err[id],
                 n_asert[id], (n_err[id] == 0 && n_chk[id] > 0) ? "PASA " : "FALLA", nombre[id]);
      $display("------------------------------------------------------------------");
      foreach (nota[id]) $display(" Nota test %02d: %s", id, nota[id]);
      $display(" Errores totales: %0d", errores_totales());
      $display("==================================================================");
    endfunction
  endclass

  // ------------------------------------------------------------------------
  // Modelos de referencia
  // ------------------------------------------------------------------------
  function automatic real coef_real(int k);
    case (k)
      0: return  1.0;
      1: return -1.0/3.0;
      2: return  2.0/15.0;
      3: return -17.0/315.0;
      4: return  62.0/2835.0;
      5: return -1382.0/155925.0;
      default: return 0.0;
    endcase
  endfunction

  // Coeficiente cuantizado en Q1.CF (INT() de Excel = floor)
  function automatic longint coef_q(int k);
    return longint'($floor(coef_real(k) * (2.0**CF)));
  endfunction

  function automatic logic signed [15:0] saturar16(longint v);
    if (v >  32767) return 16'sh7FFF;
    if (v < -32768) return 16'sh8000;
    return v[15:0];
  endfunction

  // Modelo entero bit a bit de la arquitectura serie:
  // potencias por productos sucesivos por X y truncado (floor) tras cada producto
  function automatic logic signed [15:0] modelo_serie(logic signed [15:0] x);
    longint xi = x;
    longint p  = xi;
    longint s  = xi;
    for (int k = 1; k < N_TERMS; k++) begin
      p = (p * xi) >>> FW;                 // x^(2k)
      p = (p * xi) >>> FW;                 // x^(2k+1)
      s = s + ((p * coef_q(k)) >>> CF);    // + a_k x^(2k+1)
    end
    return saturar16(s);
  endfunction

  // Modelo de la hoja Excel ('Truncar resultados parciales'):
  //   x^n = INT(x_trunc^n * 2^14)/2^14 ;  termino = INT(x^n * a_k * 2^14)/2^14
  function automatic int modelo_excel(logic signed [15:0] x);
    real xt = real'(x) / ESCALA;
    real s  = xt;
    real p, t;
    for (int k = 1; k < N_TERMS; k++) begin
      p = $floor((xt ** (2*k+1)) * ESCALA) / ESCALA;
      t = $floor(p * (real'(coef_q(k)) / (2.0**CF)) * ESCALA) / ESCALA;
      s = s + t;
    end
    return $rtoi($floor(s * ESCALA + 0.5));   // s*2^14 ya es entero
  endfunction

  function automatic real a_real(longint codigo);
    return real'(codigo) / ESCALA;
  endfunction

  function automatic real tanh_r(real x);
    return (x == 0.0) ? 0.0 : ($exp(x) - $exp(-x)) / ($exp(x) + $exp(-x));
  endfunction

  function automatic bit en_rango_trabajo(logic signed [15:0] x);
    return (int'(x) >= X_TRAB_MIN) && (int'(x) <= X_TRAB_MAX);
  endfunction

  // ------------------------------------------------------------------------
  // Clases de verificacion
  // ------------------------------------------------------------------------
  `include "transaction.svh"
  `include "driver.svh"
  `include "monitor.svh"
  `include "scoreboard.svh"

endpackage
