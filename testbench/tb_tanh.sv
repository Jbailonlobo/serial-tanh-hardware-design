//============================================================================
// tb_tanh.sv  -  Banco de pruebas del circuito tanh (arquitectura serie)
//   - Interfaz tanh_if (Figura 3) con clocking block y modports
//   - Pruebas dirigidas + aleatorias
//   - Modelo de referencia: polinomio de Taylor en real + $tanh
//============================================================================
`timescale 1ns/1ps

// ------------------------------- Interfaz -----------------------------------
interface tanh_if (input logic Clk);
  logic               ResetN;
  logic signed [15:0] X;
  logic               EnaData;
  logic signed [15:0] Y;
  logic               DataValid;

  // Muestreo/estimulo sincronizados con el reloj (evita carreras)
  clocking cb @(posedge Clk);
    default input #1ns output #2ns;
    output X, EnaData;
    input  Y, DataValid;
  endclocking

  modport dut (input Clk, ResetN, X, EnaData, output Y, DataValid);
  modport tb  (clocking cb, output ResetN);
endinterface

// ------------------------------- Testbench ----------------------------------
module tb_tanh;
  localparam int  N_TERMS = 4;
  localparam int  YI      = 3;
  localparam int  YF      = 16 - YI;
  localparam real T_CLK   = 50.0;          // 20 MHz
  localparam int  LAT     = 4*N_TERMS - 3; // ciclos de calculo tras la captura (13)
  localparam real TOL     = 4.0 / (2.0**YF); // tolerancia frente a Taylor (4 LSB)

  logic Clk = 1'b0;
  always #(T_CLK/2) Clk = ~Clk;

  tanh_if vif (Clk);

  tanh_serie #(.N_TERMS(N_TERMS), .YI(YI)) dut (
    .Clk      (vif.Clk),
    .ResetN   (vif.ResetN),
    .X        (vif.X),
    .EnaData  (vif.EnaData),
    .Y        (vif.Y),
    .DataValid(vif.DataValid)
  );

  // ----------------------- Modelo de referencia -----------------------------
  function automatic real taylor(real x);
    real c[6] = '{1.0, -1.0/3.0, 2.0/15.0, -17.0/315.0, 62.0/2835.0, -1382.0/155925.0};
    real s = 0.0;
    for (int k = 0; k < N_TERMS; k++) s += c[k] * (x ** (2*k+1));
    return s;
  endfunction

  function automatic real fabs(real a);
    return (a < 0.0) ? -a : a;
  endfunction

  int n_ok = 0, n_err = 0, latency;
  real max_err_taylor = 0.0, max_err_tanh_conv = 0.0;

  // ----------------------- Tareas -------------------------------------------
  task automatic reset_dut();
    vif.ResetN     = 1'b0;
    vif.cb.EnaData <= 1'b0;
    vif.cb.X       <= '0;
    repeat (3) @(vif.cb);
    vif.ResetN = 1'b1;
    @(vif.cb);
  endtask

  // Envia un dato (EnaData = 1 ciclo), espera DataValid y comprueba
  task automatic send_and_check(input logic signed [15:0] xin);
    real x, y, yref, e;
    x = real'(xin) / (2.0**14);
    vif.cb.X       <= xin;
    vif.cb.EnaData <= 1'b1;
    @(vif.cb);
    vif.cb.EnaData <= 1'b0;
    latency = 0;
    do begin @(vif.cb); latency++; end while (!vif.cb.DataValid && latency < 100);

    y    = real'(vif.cb.Y) / (2.0**YF);
    yref = taylor(x);
    e    = fabs(y - yref);
    if (e > max_err_taylor) max_err_taylor = e;
    if ((x < 1.5) && (x > -1.5) && (fabs(y - $tanh(x)) > max_err_tanh_conv))
      max_err_tanh_conv = fabs(y - $tanh(x));

    // DataValid se muestrea (skew de entrada) un flanco despues de activarse
    if (latency - 1 != LAT && latency < 100) begin
      n_err++; $error("Latencia %0d ciclos, se esperaban %0d", latency-1, LAT);
    end

    if (latency >= 100) begin
      n_err++; $error("Timeout: X=%f no genera DataValid", x);
    end else if (e > TOL) begin
      n_err++;
      $error("X=%9.6f  Y=%9.6f  Taylor=%9.6f  tanh=%9.6f  err=%g", x, y, yref, $tanh(x), e);
    end else n_ok++;
  endtask

  // ----------------------- Secuencia de pruebas -----------------------------
  initial begin
    reset_dut();

    // 1) Casos dirigidos: 0, +-0.5, +-1, extremos del rango
    send_and_check(16'sd0);
    $display("Latencia: DataValid se activa %0d ciclos tras el flanco que captura EnaData", latency-1);
    send_and_check( 16'sd8192);   //  0.5
    send_and_check(-16'sd8192);   // -0.5
    send_and_check( 16'sd16384);  //  1.0
    send_and_check(-16'sd16384);  // -1.0
    send_and_check( 16'sd1);      //  LSB
    send_and_check(-16'sd1);
    send_and_check( 16'sh7FFF);   //  ~2
    send_and_check( 16'sh8000);   //  -2

    // 2) Barrido
    for (int i = -32768; i < 32768; i += 512)
      send_and_check(16'(i));

    // 3) Aleatorios
    repeat (500) send_and_check($urandom());

    // 4) Reset asincrono en mitad de un calculo
    vif.cb.X <= 16'sd8192; vif.cb.EnaData <= 1'b1; @(vif.cb);
    vif.cb.EnaData <= 1'b0; repeat (5) @(vif.cb);
    #7 vif.ResetN = 1'b0;
    #1 if (vif.DataValid !== 1'b0 || vif.Y !== '0) begin
      n_err++; $error("El reset asincrono no inicializa las salidas");
    end
    @(vif.cb); vif.ResetN = 1'b1; @(vif.cb);
    send_and_check(16'sd8192);    // el circuito sigue funcionando tras el reset

    $display("--------------------------------------------------------");
    $display(" N_TERMS = %0d   Y en Q%0d.%0d", N_TERMS, YI, YF);
    $display(" Pruebas OK = %0d   Errores = %0d", n_ok, n_err);
    $display(" Error max. frente a Taylor        = %g", max_err_taylor);
    $display(" Error max. frente a tanh (|x|<1.5) = %g", max_err_tanh_conv);
    $display("--------------------------------------------------------");
    $finish;
  end

  // Asercion: DataValid dura exactamente un ciclo
  property p_dv_pulse;
    @(posedge Clk) disable iff (!vif.ResetN) vif.DataValid |=> !vif.DataValid;
  endproperty
  assert property (p_dv_pulse) else $error("DataValid dura mas de un ciclo");

endmodule
