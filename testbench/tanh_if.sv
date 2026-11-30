//============================================================================
// tanh_if.sv  -  Interfaz del circuito tanh (Figura 3) con aserciones
//
//   drv_cb : el driver aplica X y EnaData 2 ns despues del flanco
//   mon_cb : el monitor muestrea justo antes del flanco (#1step)
//
//   Aserciones concurrentes (los fallos se cuentan en el test en curso):
//     A1  DataValid dura exactamente un ciclo
//     A2  Peticion con el circuito libre -> resultado exactamente LAT ciclos
//         despues, sin DataValid intermedio
//     A3  Con DataValid = 0, Y conserva su valor
//     A4  DataValid solo aparece LAT ciclos despues de una captura
//         (no hay resultados espontaneos)
//     A5  Tras el reset, Y y DataValid nunca valen X/Z
//
//   Nota sobre el muestreo: el valor de EnaData visto en el flanco de captura
//   y el de DataValid visto LAT+1 flancos despues (DataValid se activa en el
//   flanco LAT y se muestrea en el LAT+1).
//============================================================================
`timescale 1ns/1ps

interface tanh_if (input logic Clk);
  import tanh_pkg::*;

  logic               ResetN;
  logic signed [15:0] X;
  logic               EnaData;
  logic signed [15:0] Y;
  logic               DataValid;

  clocking drv_cb @(posedge Clk);
    default input #1step output #2ns;
    output X, EnaData;
    input  Y, DataValid;
  endclocking

  clocking mon_cb @(posedge Clk);
    default input #1step;
    input X, EnaData, Y, DataValid, ResetN;
  endclocking

  modport dut (input Clk, ResetN, X, EnaData, output Y, DataValid);
  modport drv (clocking drv_cb, output ResetN, input Clk, Y, DataValid);
  modport mon (clocking mon_cb, input Clk, ResetN);

  // ---- Modelo de ocupacion para las aserciones (no forma parte del DUT) ----
  int unsigned ocup;                     // 0 = libre, 1..LAT = ciclo de calculo
  bit          tras_reset = 0;
  bit          res_esperado;             // 1 en el ciclo en que debe estar DataValid

  always @(posedge Clk or negedge ResetN)
    if (!ResetN) begin
      ocup       <= 0;
      tras_reset <= 1;
    end
    else if (ocup != 0) ocup <= (ocup == LAT) ? 0 : ocup + 1;
    else if (EnaData)   ocup <= 1;

  // Se activa en el flanco LAT tras la captura, el mismo en que el DUT
  // activa DataValid (equivale a $past(EnaData, LAT+1) con el circuito libre)
  always @(posedge Clk or negedge ResetN)
    if (!ResetN) res_esperado <= 1'b0;
    else         res_esperado <= (ocup == LAT);

  // ---- A1: DataValid dura un ciclo ----
  A1_dv_un_ciclo: assert property (
    @(posedge Clk) disable iff (!ResetN)
      DataValid |=> !DataValid)
    else tb_report::fallo_asercion("A1", "DataValid dura mas de un ciclo");

  // ---- A2: latencia exacta ----
  A2_latencia: assert property (
    @(posedge Clk) disable iff (!ResetN)
      (EnaData && ocup == 0) |=> (!DataValid)[*LAT] ##1 DataValid)
    else tb_report::fallo_asercion("A2", $sformatf("el resultado no llega exactamente %0d ciclos despues de la captura", LAT));

  // ---- A3: Y estable sin DataValid ----
  A3_y_estable: assert property (
    @(posedge Clk) disable iff (!ResetN)
      !DataValid |-> $stable(Y))
    else tb_report::fallo_asercion("A3", "Y cambia con DataValid = 0");

  // ---- A4: no hay resultados sin peticion ----
  A4_sin_peticion: assert property (
    @(posedge Clk) disable iff (!ResetN)
      DataValid |-> res_esperado)
    else tb_report::fallo_asercion("A4", "DataValid sin una captura LAT ciclos antes (resultado espontaneo)");

  // ---- A5: salidas definidas tras el reset ----
  A5_sin_x: assert property (
    @(posedge Clk) disable iff (!ResetN || !tras_reset)
      !$isunknown({Y, DataValid}))
    else tb_report::fallo_asercion("A5", "Y o DataValid con valor X/Z");

  // Cobertura de las aserciones principales (xsim no soporta 'cover property';
  // en QuestaSim se compilan y aparecen en el informe de cobertura)
`ifndef XILINX_SIMULATOR
  C2_resultado:  cover property (@(posedge Clk) disable iff (!ResetN)
                   (EnaData && ocup == 0) ##(LAT+1) DataValid);
  C_peticion_ocupado: cover property (@(posedge Clk) disable iff (!ResetN)
                   EnaData && ocup != 0);
`endif

endinterface
