//============================================================================
// tb_top.sv  -  Modulo testbench: reloj, interfaz, DUT y test
//============================================================================
`timescale 1ns/1ps

module tb_top;
  import tanh_pkg::*;

  logic Clk = 1'b0;
  always #(T_CLK/2) Clk = ~Clk;          // 20 MHz

  tanh_if vif (Clk);

  tanh_serie #(
    .N_TERMS (N_TERMS),
    .nInt_Aux_D      (nInt_Aux_D),
    .nFrac_Aux_D      (nFrac_Aux_D),
    .nFrac_Coeff      (nFrac_Coeff)
  ) dut (
    .Clk       (vif.Clk),
    .ResetN    (vif.ResetN),
    .X         (vif.X),
    .EnaData   (vif.EnaData),
    .Y         (vif.Y),
    .DataValid (vif.DataValid)
  );

  tanh_test test (vif);

  // Seguridad: termina si la simulacion se bloquea
  initial begin
    #(5ms);
    $fatal(1, "Tiempo maximo de simulacion superado");
  end

endmodule
