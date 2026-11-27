
//============================================================================
// Digital Mocroelectronics
// Engineer 1: José Bailón Lobo | NIA: 100471966
// Engineer 2: Mónica López Trujillo | NIA: 100604885
// Engineer 3: Paola Montes García | NIA: 100495721
// 
// Design Name: Calculo de tanh(X) por Serie de Taylor. Arquitectura SERIE
// Module Name: ejem
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//
//   tanh(x) ~ x + a3*x^3 + a5*x^5 + a7*x^7      (a3=-1/3, a5=2/15, a7=-17/315)
//
//   X : 16 bits CA2, Q2.14  (rango [-2, 2))
//   Y : 16 bits CA2, Q3.13  (|p(x)| <= 3.31 en [-2,2) con 4 terminos)
//   Formato interno (Aux_D, Temp, Salida, coeficientes): 32 bits, Q10.22
//
//   Entradas:
//     Start     : 0 -> X_reg          1 -> producto del multiplicador
//     Load      : 0 -> Temp           1 -> salida del mux Start
//     Ena_1     : 0 -> carga Aux_D    1 -> Aux_D conserva su valor
//     Ena_2     : 0 -> Salida<=Salida+Aux_D   1 -> Salida conserva su valor
//     Load_Temp : 1 -> Temp <= Aux_D  0 -> Temp conserva su valor
//     Sel_1     : 0 -> X              1 -> coeficiente (Sel_2)
//     Sel_2     : 00 -> 1, 01 -> a3, 10 -> a5, 11 -> a7
//
//   Secuencia (N = 4 terminos): ciclo 0 de captura + 13 ciclos de calculo
//     C0  ESPERA, EnaData=1 : X_reg<=X ; Aux_D, Temp, Salida <= 0
//     C1  Aux_D <= X
//     C2  Aux_D <= X^2      ; Salida <= X
//     C3  Aux_D <= X^3
//     C4  Aux_D <= a3*X^3   ; Temp <= X^3
//     C5  Aux_D <= Temp(X^3); Salida <= X + a3X^3
//     C6  Aux_D <= X^4
//     C7  Aux_D <= X^5
//     C8  Aux_D <= a5*X^5   ; Temp <= X^5
//     C9  Aux_D <= Temp(X^5); Salida <= ... + a5X^5
//     C10 Aux_D <= X^6
//     C11 Aux_D <= X^7
//     C12 Aux_D <= a7*X^7   ; Temp <= X^7
//     C13 Aux_D <= X        ; Salida <= ... + a7X^7 ; Y <= resultado ; DataValid
//
//   En general: 4*N_TERMS - 3 ciclos de calculo tras el flanco de captura.
//============================================================================

module tanh_serie #(
  parameter int N_TERMS = 4,           // nº de terminos (>= 2)
  parameter int W       = 32,          // ancho interno
  parameter int FW      = 22,          // bits fraccionarios internos (Q10.22)
  parameter int YI      = 3            // bits de parte entera de Y (incl. signo)
)(
  input  logic               Clk,
  input  logic               ResetN,     // asincrono, activo a nivel bajo
  input  logic signed [15:0] X,          // Q2.14
  input  logic               EnaData,    // dato nuevo (1 ciclo)
  output logic signed [15:0] Y,          // Q(YI).(16-YI)
  output logic               DataValid   // resultado valido (1 ciclo)
);

  localparam int XF     = 14;                    // bits fraccionarios de X
  localparam int YF     = 16 - YI;               // bits fraccionarios de Y
  localparam int KW     = $clog2(N_TERMS);       // ancho de Sel_2
  localparam int NCYC   = 4*N_TERMS - 3;         // ciclos de calculo (13)
  localparam int CW     = $clog2(NCYC + 1);      // ancho del contador

  // ---------------- Coeficientes a_k en Q(W-FW).FW ------------------------
  function automatic logic signed [W-1:0] coef(input int k);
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
    return $rtoi(c * (2.0**FW) + ((c >= 0.0) ? 0.5 : -0.5));   // redondeo
  endfunction

  logic signed [W-1:0] COEF [N_TERMS];
  generate
    for (genvar i = 0; i < N_TERMS; i++) begin : g_coef
      assign COEF[i] = coef(i);
    end
  endgenerate

  // ---------------- Señales de control ------------------------------------
  logic          Start, Load, Ena_1, Ena_2, Load_Temp, Sel_1;
  logic [KW-1:0] Sel_2;
  logic          Clr;                    // puesta a cero de registros (ciclo 0)
  logic          Fin;                    // ultimo ciclo de calculo

  typedef enum logic {ESPERA, CALCULO} estado_t;
  estado_t       estado;
  logic [CW-1:0] ciclo;                  // 1 .. NCYC

  // ---------------- Ruta de datos ------------------------------------------
  logic signed [15:0]    X_reg;
  logic signed [W-1:0]   Xint;
  logic signed [W-1:0]   Aux_D, Temp, Salida;
  logic signed [W-1:0]   OpB, Mult, Suma, MuxStart, MuxLoad;
  logic signed [2*W-1:0] Prod;

  assign Xint     = W'(X_reg) <<< (FW - XF);         // Q2.14 -> Q10.22
  assign OpB      = Sel_1 ? COEF[Sel_2] : Xint;      // muxes Sel_2 / Sel_1
  assign Prod     = Aux_D * OpB;
  assign Mult     = Prod[FW +: W];                   // truncado a FW bits frac.
  assign MuxStart = Start ? Mult : Xint;
  assign MuxLoad  = Load  ? MuxStart : Temp;
  assign Suma     = Salida + Aux_D;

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

  // Salida (Ena_2 activo a nivel bajo)
  always_ff @(posedge Clk or negedge ResetN)
    if (!ResetN)     Salida <= '0;
    else if (Clr)    Salida <= '0;
    else if (!Ena_2) Salida <= Suma;

  // ---------------- Unidad de control --------------------------------------
  always_ff @(posedge Clk or negedge ResetN)
    if (!ResetN) begin
      estado <= ESPERA;
      ciclo  <= '0;
    end else begin
      unique case (estado)
        ESPERA:  if (EnaData) begin estado <= CALCULO; ciclo <= CW'(1); end
        CALCULO: if (Fin)     begin estado <= ESPERA;  ciclo <= '0;     end
                 else         ciclo <= ciclo + 1'b1;
      endcase
    end

  assign Clr = (estado == ESPERA) && EnaData;
  assign Fin = (estado == CALCULO) && (ciclo == CW'(NCYC));

  // Decodificacion de las señales de control segun el ciclo
  //   C1: carga X | C2: X^2 y suma X | C3: X^3
  //   A partir de C4 se repite un patron de 4 ciclos por termino k:
  //     fase 0: a_k*x^(2k+1), Temp <= x^(2k+1)
  //     fase 1: Salida += a_k*x^(2k+1), Aux_D <= Temp
  //     fase 2: x^(2k+2)
  //     fase 3: x^(2k+3)
  always_comb begin
    int c, fase, k;
    // Valores por defecto: no se carga nada
    Start = 1'b1; Load = 1'b1; Ena_1 = 1'b1; Ena_2 = 1'b1;
    Load_Temp = 1'b0; Sel_1 = 1'b0; Sel_2 = '0;
    c    = int'(ciclo);
    fase = (c - 4) % 4;
    k    = (c - 4) / 4 + 1;

    if (estado == CALCULO) begin
      if (c == 1) begin                       // Aux_D <= X
        Start = 1'b0; Ena_1 = 1'b0;
      end else if (c == 2) begin              // Aux_D <= X^2 ; Salida <= X
        Ena_1 = 1'b0; Ena_2 = 1'b0;
      end else if (c == 3) begin              // Aux_D <= X^3
        Ena_1 = 1'b0;
      end else begin
        unique case (fase)
          0: begin                            // Aux_D <= a_k*x^(2k+1) ; Temp <= x^(2k+1)
               Sel_1 = 1'b1; Sel_2 = KW'(k); Ena_1 = 1'b0; Load_Temp = 1'b1;
             end
          1: begin                            // Salida += Aux_D
               Ena_2 = 1'b0; Ena_1 = 1'b0;
               if (Fin) Start = 1'b0;         // ultimo ciclo: Aux_D <= X
               else     Load  = 1'b0;         // Aux_D <= Temp
             end
          2, 3: Ena_1 = 1'b0;                 // Aux_D <= Aux_D * X
        endcase
      end
    end
  end

  // ---------------- Registro de salida con saturacion ----------------------
  // En el ultimo flanco se registra Salida + Aux_D (el mismo valor que
  // se guarda en Salida) y se activa DataValid.
  localparam int SH = FW - YF;
  logic signed [W-1:0] Yfull;
  logic signed [15:0]  Ysat;
  assign Yfull = Suma >>> SH;
  always_comb
    if      (Yfull >  W'(32767))  Ysat = 16'sh7FFF;
    else if (Yfull < -W'(32768))  Ysat = 16'sh8000;
    else                          Ysat = Yfull[15:0];

  always_ff @(posedge Clk or negedge ResetN)
    if (!ResetN) begin
      Y <= '0; DataValid <= 1'b0;
    end else begin
      DataValid <= Fin;
      if (Fin) Y <= Ysat;
    end

endmodule
