//============================================================================
// transaction.svh  -  Transaccion: una operacion completa del circuito tanh
//   El driver usa 'x' (y 'espera'); el monitor rellena captura, resultado y
//   latencia; el scoreboard añade la comparacion con Excel y el error.
//============================================================================
class tanh_transaction;

  // ---- Estimulo ----
  rand bit signed [15:0] x;              // entrada Q2.14
  rand bit               en_trabajo;     // la muestra cae en el rango de trabajo
  rand int unsigned      espera;         // ciclos extra de reposo tras el resultado

  // Dominio de entrada [-pi/2, pi/2]; 60 % de las muestras en el rango de trabajo
  constraint c_rango   { x inside {[X_DOM_MIN:X_DOM_MAX]}; }
  constraint c_trabajo { en_trabajo dist {1 := 60, 0 := 40};
                         en_trabajo -> (x inside {[X_TRAB_MIN:X_TRAB_MAX]});
                        !en_trabajo -> !(x inside {[X_TRAB_MIN:X_TRAB_MAX]}); }
  constraint c_espera  { espera dist {0 := 70, [1:3] := 30}; }

  // ---- Observado / calculado ----
  int                test_id;
  logic signed [15:0] y;                 // salida del DUT
  logic signed [15:0] y_serie;           // modelo bit a bit
  int                y_excel;            // modelo de la hoja Excel
  int                ciclo_captura;
  int                ciclo_resultado;
  int                latencia;           // ciclos de calculo (debe ser LAT)

  function new(logic signed [15:0] x_ini = 0);
    x = x_ini;
  endfunction

  function real x_real();   return a_real(x);  endfunction
  function real y_real();   return a_real(y);  endfunction

  // Error relativo frente a tanh(x) de la entrada cuantizada
  function real err_rel();
    real t = tanh_r(x_real());
    if (t == 0.0) return 0.0;
    return (y_real() > t) ? (y_real() - t) / ((t > 0) ? t : -t)
                          : (t - y_real()) / ((t > 0) ? t : -t);
  endfunction

  function tanh_transaction copy();
    copy = new();
    copy.x = x;  copy.en_trabajo = en_trabajo;  copy.espera = espera;
    copy.test_id = test_id;  copy.y = y;  copy.y_serie = y_serie;  copy.y_excel = y_excel;
    copy.ciclo_captura = ciclo_captura;  copy.ciclo_resultado = ciclo_resultado;
    copy.latencia = latencia;
  endfunction

  function string convert2string();
    return $sformatf("T%02d X=%6d (%8.5f) Y=%6d (%8.5f) serie=%6d excel=%6d tanh=%8.5f err=%6.3f%% lat=%0d",
                     test_id, x, x_real(), y, y_real(), y_serie, y_excel,
                     tanh_r(x_real()), 100.0*err_rel(), latencia);
  endfunction

endclass
