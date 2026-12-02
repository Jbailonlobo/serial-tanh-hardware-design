
`timescale 1ns/1ps

module tanh_serie #(
  parameter int N_TERMS = 4,     // nº de terminos (>= 2)
  parameter int nInt_Aux_D      = 6,     // bits enteros de Aux_D y Temp (incl. signo)
  parameter int nFrac_Aux_D      = 8,     // bits fraccionarios de Aux_D y Temp
  parameter int nFrac_Coeff      = 7      // bits fraccionarios de los coeficientes
)(
  input  logic               Clk,
  input  logic               ResetN,     // asincrono, activo a nivel bajo
  input  logic signed [15:0] X,          // Q2.14
  input  logic               EnaData,    // dato nuevo (1 ciclo)
  output logic signed [15:0] Y,          // Q2.14
  output logic               DataValid   // resultado valido (1 ciclo)
);

  localparam int X_frac   = 14;                      // bits fraccionarios de X, Y y Salida
  localparam int W_Aux_D   = nInt_Aux_D + nFrac_Aux_D;                 // ancho de Aux_D / Temp   (14)
  localparam int W_prod   = W_Aux_D + 16;                 // ancho del producto      (30, Q8.22)
  localparam int EW   = nInt_Aux_D + X_frac;                 // operandos de la suma    (20, Q6.14)
  localparam int W_sum   = EW + 1;                  // resultado de la suma    (21, Q7.14)
  localparam int W_Sel2   = $clog2(N_TERMS);         // ancho de Sel_2
  localparam int N_cycle = 4*N_TERMS - 3;           // ciclos de calculo (13)
  localparam int W_counter   = $clog2(N_cycle + 1);        // ancho del contador

  // ---------------- Coeficientes: Q1.nFrac_Coeff truncados, ampliados a Q2.14 --------
  function automatic logic signed [15:0] coef(input int k);
    real c;
    case (k)
      0: c =  1.0;
      1: c = -1.0/3.0;
      2: c =  2.0/15.0;
      3: c = -17.0/315.0;
      4: c =  62.0/2835.0;
      5: c = -1382.0/155925.0;
      default: c = 0.0;
    endcase
    if (k == 0) return 16'sd1 <<< X_frac;                      // +1 exacto
    return 16'($rtoi($floor(c * (2.0**nFrac_Coeff)))) <<< (X_frac - nFrac_Coeff); // INT() de Excel = floor
  endfunction

  logic signed [15:0] COEF [N_TERMS];
  generate
    for (genvar i = 0; i < N_TERMS; i++) begin : g_coef
      assign COEF[i] = coef(i);
    end
  endgenerate

  // ---------------- Señales de control ------------------------------------
  logic          Start, Load, Ena_1, Ena_2, Load_Temp, Sel_1;
  logic [W_Sel2-1:0] Sel_2;
  logic          Clr;                    // ciclo 0: inicializa los registros
  logic          Fin;                    // ultimo ciclo de calculo

  typedef enum logic {ESPERA, CALCULO} estado_t;
  estado_t       estado;
  logic [W_counter-1:0] ciclo;                  // 1 .. N_cycle

  // ---------------- Ruta de datos ------------------------------------------
  logic signed [15:0]   X_reg;           // Q2.14
  logic signed [W_Aux_D-1:0] Xa;              // X en Q6.8
  logic signed [W_Aux_D-1:0] Aux_D, Temp;     // Q6.8
  logic signed [15:0]   Salida;          // Q2.14
  logic signed [15:0]   OpB;             // Q2.14
  logic signed [W_prod-1:0] Prod;            // Q8.22
  logic signed [W_Aux_D-1:0] Mult, MuxStart, MuxLoad;
  logic signed [EW-1:0] AuxExt, SalExt;  // Q6.14
  logic signed [W_sum-1:0] Suma;            // Q7.14

  assign Xa       = W_Aux_D'(X_reg >>> (X_frac - nFrac_Aux_D));      // Q2.14 -> Q6.8 (floor)
  assign OpB      = Sel_1 ? COEF[Sel_2] : X_reg;   // muxes Sel_2 / Sel_1
  assign Prod     = Aux_D * OpB;                   // Q8.22
  assign Mult     = W_Aux_D'(Prod >>> X_frac);              // Q8.22 -> Q6.8 (floor)
  assign MuxStart = Start ? Mult : Xa;
  assign MuxLoad  = Load  ? MuxStart : Temp;
  assign AuxExt   = EW'(Aux_D) <<< (X_frac - nFrac_Aux_D);      // Q6.8  -> Q6.14 (ceros)
  assign SalExt   = EW'(Salida);                   // Q2.14 -> Q6.14 (signo)
  assign Suma     = W_sum'(AuxExt) + W_sum'(SalExt);     // Q7.14

  // Registro de entrada X
  always_ff @(posedge Clk or negedge ResetN)
    if (!ResetN)  X_reg <= '0;
    else if (Clr) X_reg <= X;

  // Aux_D (Ena_1 activo a nivel bajo)
  always_ff @(posedge Clk or negedge ResetN)
    if (!ResetN)     Aux_D <= '0;
    else if (Clr)    Aux_D <= '0;
    else if (!Ena_1) Aux_D <= MuxLoad;

  // Temp
  always_ff @(posedge Clk or negedge ResetN)
    if (!ResetN)        Temp <= '0;
    else if (Clr)       Temp <= '0;
    else if (Load_Temp) Temp <= Aux_D;

  // Salida (Ena_2 activo a nivel bajo). En la captura se carga X en Q2.14.
  always_ff @(posedge Clk or negedge ResetN)
    if (!ResetN)     Salida <= '0;
    else if (Clr)    Salida <= '0;
    else if (!Ena_2) Salida <= Suma[15:0];       // Q7.14 -> Q2.14

  // ---------------- Unidad de control --------------------------------------
  always_ff @(posedge Clk or negedge ResetN)
    if (!ResetN) begin
      estado <= ESPERA;
      ciclo  <= '0;
    end else begin
      case (estado)
        ESPERA:  if (EnaData) begin estado <= CALCULO; ciclo <= W_counter'(1); end
        CALCULO: if (Fin)     begin estado <= ESPERA;  ciclo <= '0;     end
                 else         ciclo <= ciclo + 1'b1;
        default: begin estado <= ESPERA; ciclo <= '0; end
      endcase
    end

  assign Clr = (estado == ESPERA) && EnaData;
  assign Fin = (estado == CALCULO) && (ciclo == W_counter'(N_cycle));

  // Decodificacion de las señales de control segun el ciclo
  //   C1: carga X | C2: X^2 | C3: X^3
  //   A partir de C4 se repite un patron de 4 ciclos por termino k:
  //     fase 0: a_k*x^(2k+1), Temp <= x^(2k+1)
  //     fase 1: Salida += a_k*x^(2k+1), Aux_D <= Temp
  //     fase 2: x^(2k+2)
  //     fase 3: x^(2k+3)
  always_comb begin
    int c, fase, k;
    Start = 1'b1; Load = 1'b1; Ena_1 = 1'b1; Ena_2 = 1'b1;
    Load_Temp = 1'b0; Sel_1 = 1'b0; Sel_2 = '0;
    c    = int'(ciclo);
    fase = (c - 4) % 4;
    k    = (c - 4) / 4 + 1;

    if (estado == CALCULO) begin
      if (c == 1) begin                       // Aux_D <= X
        Start = 1'b0; Ena_1 = 1'b0;
      end else if (c == 2 ) begin    // Aux_D <= X^2, X^3
        Ena_1 = 1'b0;
        Ena_2 = 1'b0;
      end else if (c == 3 ) begin    // Aux_D <= X^2, X^3
        Ena_1 = 1'b0;
      end else begin
        case (fase)
          0: begin                            // Aux_D <= a_k*x^(2k+1) ; Temp <= x^(2k+1)
               Sel_1 = 1'b1; Sel_2 = W_Sel2'(k); Ena_1 = 1'b0; Load_Temp = 1'b1;
             end
          1: begin                            // Salida += Aux_D
               Ena_2 = 1'b0; Ena_1 = 1'b0;
               if (Fin) Start = 1'b0;         // ultimo ciclo: Aux_D <= X
               else     Load  = 1'b0;         // Aux_D <= Temp
             end
          default: Ena_1 = 1'b0;              // fases 2 y 3: Aux_D <= Aux_D * X
        endcase
      end
    end
  end

  // ---------------- Registro de salida -------------------------------------
  always_ff @(posedge Clk or negedge ResetN)
    if (!ResetN) begin
      Y <= '0; DataValid <= 1'b0;
    end else begin
      DataValid <= Fin;
      if (Fin) Y <= Suma[15:0];
    end

endmodule
