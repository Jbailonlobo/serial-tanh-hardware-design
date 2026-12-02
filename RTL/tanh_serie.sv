`timescale 1ns/1ps

//============================================================================
//   tanh(x) ~ x + a3*x^3 + a5*x^5 + a7*x^7      (a3=-1/3, a5=2/15, a7=-17/315)
//
//   X, Y, Salida : Q2.14 | Aux_D, Temp : Q6.8 | coeficientes Q1.7 ampliados a Q2.14
//
//   Señales de control:
//     Start     : 0 -> X (Q6.8)       1 -> producto del multiplicador
//     Load      : 0 -> Temp           1 -> salida del mux Start
//     Ena_1     : 0 -> carga Aux_D    1 -> Aux_D conserva su valor
//     Ena_2     : 0 -> Salida <= Salida + Aux_D   1 -> Salida conserva su valor
//     Load_Temp : 1 -> Temp <= Aux_D  0 -> Temp conserva su valor
//     Sel_1     : 0 -> X              1 -> coeficiente (Sel_2)
//     Sel_2     : 00 -> 1, 01 -> a3, 10 -> a5, 11 -> a7
//
//   Secuencia: ciclo 0 de captura + 13 ciclos de calculo (4 terminos)
//     C0  ESPERA, EnaData=1 : X_reg <= X ; Aux_D, Temp, Salida <= 0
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
//============================================================================

module tanh_serie #(
  parameter int N_TERMS     = 4,     // nº de terminos (la maquina de estados esta hecha para 4)
  parameter int nInt_Aux_D  = 6,     // bits enteros de Aux_D y Temp (incl. signo)
  parameter int nFrac_Aux_D = 8,     // bits fraccionarios de Aux_D y Temp
  parameter int nFrac_Coeff = 7      // bits fraccionarios de los coeficientes
)(
  input  logic               Clk,
  input  logic               ResetN,     // asincrono, activo a nivel bajo
  input  logic signed [15:0] X,          // Q2.14
  input  logic               EnaData,    // dato nuevo (1 ciclo)
  output logic signed [15:0] Y,          // Q2.14
  output logic               DataValid   // resultado valido (1 ciclo)
);

  localparam int X_frac  = 14;                         // bits fraccionarios de X, Y y Salida
  localparam int W_Aux_D = nInt_Aux_D + nFrac_Aux_D;   // ancho de Aux_D / Temp   (14, Q6.8)
  localparam int W_prod  = W_Aux_D + 16;               // ancho del producto      (30, Q8.22)
  localparam int EW      = nInt_Aux_D + X_frac;        // operandos de la suma    (20, Q6.14)
  localparam int W_sum   = EW + 1;                     // resultado de la suma    (21, Q7.14)

  // La secuencia de estados esta escrita para 4 terminos
  initial
    if (N_TERMS != 4) $fatal(1, "tanh_serie: la maquina de estados solo admite N_TERMS = 4");

  // ---------------- Coeficientes: Q1.nFrac_Coeff truncados, ampliados a Q2.14 --------
  function automatic logic signed [15:0] coef(input int k);
    real c;
    case (k)
      0: c =  1.0;
      1: c = -1.0/3.0;
      2: c =  2.0/15.0;
      3: c = -17.0/315.0;
      default: c = 0.0;
    endcase
    if (k == 0) return 16'sd1 <<< X_frac;                                            // +1 exacto
    return 16'($rtoi($floor(c * (2.0**nFrac_Coeff)))) <<< (X_frac - nFrac_Coeff);   // INT() de Excel = floor
  endfunction

  logic signed [15:0] COEF [4];
  assign COEF[0] = coef(0);    // 1
  assign COEF[1] = coef(1);    // a3
  assign COEF[2] = coef(2);    // a5
  assign COEF[3] = coef(3);    // a7

  // ---------------- Señales de control ------------------------------------
  logic       Start, Load, Ena_1, Ena_2, Load_Temp, Sel_1;
  logic [1:0] Sel_2;
  logic       Clr;                       // ciclo 0: inicializa los registros
  logic       Fin;                       // ultimo ciclo de calculo

  // ---------------- Ruta de datos ------------------------------------------
  logic signed [15:0]        X_reg;      // Q2.14
  logic signed [W_Aux_D-1:0] Xa;         // X en Q6.8
  logic signed [W_Aux_D-1:0] Aux_D, Temp;// Q6.8
  logic signed [15:0]        Salida;     // Q2.14
  logic signed [15:0]        OpB;        // Q2.14
  logic signed [W_prod-1:0]  Prod;       // Q8.22
  logic signed [W_Aux_D-1:0] Mult, MuxStart, MuxLoad;
  logic signed [EW-1:0]      AuxExt, SalExt;  // Q6.14
  logic signed [W_sum-1:0]   Suma;       // Q7.14

  assign Xa       = W_Aux_D'(X_reg >>> (X_frac - nFrac_Aux_D));   // Q2.14 -> Q6.8 (floor)
  assign OpB      = Sel_1 ? COEF[Sel_2] : X_reg;                  // muxes Sel_2 / Sel_1
  assign Prod     = Aux_D * OpB;                                  // Q8.22
  assign Mult     = W_Aux_D'(Prod >>> X_frac);                    // Q8.22 -> Q6.8 (floor)
  assign MuxStart = Start ? Mult : Xa;
  assign MuxLoad  = Load  ? MuxStart : Temp;
  assign AuxExt   = EW'(Aux_D) <<< (X_frac - nFrac_Aux_D);        // Q6.8  -> Q6.14 (ceros)
  assign SalExt   = EW'(Salida);                                  // Q2.14 -> Q6.14 (signo)
  assign Suma     = W_sum'(AuxExt) + W_sum'(SalExt);              // Q7.14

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

  // Salida (Ena_2 activo a nivel bajo). En la captura se pone a 0.
  always_ff @(posedge Clk or negedge ResetN)
    if (!ResetN)     Salida <= '0;
    else if (Clr)    Salida <= '0;
    else if (!Ena_2) Salida <= Suma[15:0];       // Q7.14 -> Q2.14

  // ---------------- Unidad de control: un estado por ciclo -----------------
  typedef enum logic [3:0] {
    ESPERA,
    CICLO_1,  CICLO_2,  CICLO_3,  CICLO_4,
    CICLO_5,  CICLO_6,  CICLO_7,  CICLO_8,
    CICLO_9,  CICLO_10, CICLO_11, CICLO_12,
    CICLO_13
  } estado_t;

  estado_t estado, siguiente;

  // Registro de estado
  always_ff @(posedge Clk or negedge ResetN)
    if (!ResetN) estado <= ESPERA;
    else         estado <= siguiente;

  // Estado siguiente: avanza un estado por flanco
  always_comb
    case (estado)
      ESPERA:   siguiente = EnaData ? CICLO_1 : ESPERA;
      CICLO_1:  siguiente = CICLO_2;
      CICLO_2:  siguiente = CICLO_3;
      CICLO_3:  siguiente = CICLO_4;
      CICLO_4:  siguiente = CICLO_5;
      CICLO_5:  siguiente = CICLO_6;
      CICLO_6:  siguiente = CICLO_7;
      CICLO_7:  siguiente = CICLO_8;
      CICLO_8:  siguiente = CICLO_9;
      CICLO_9:  siguiente = CICLO_10;
      CICLO_10: siguiente = CICLO_11;
      CICLO_11: siguiente = CICLO_12;
      CICLO_12: siguiente = CICLO_13;
      CICLO_13: siguiente = ESPERA;
      default:  siguiente = ESPERA;
    endcase

  assign Clr = (estado == ESPERA) && EnaData;
  assign Fin = (estado == CICLO_13);

  // Salidas de control de cada estado
  always_comb begin
    // Valores por defecto: no se carga nada
    Start = 1'b1; Load = 1'b1; Ena_1 = 1'b1; Ena_2 = 1'b1;
    Load_Temp = 1'b0; Sel_1 = 1'b0; Sel_2 = 2'b00;

    case (estado)
      CICLO_1: begin                    // Aux_D <= X
        Start = 1'b0; Ena_1 = 1'b0;
      end
      CICLO_2: begin                    // Aux_D <= X^2 ; Salida <= X
        Ena_1 = 1'b0; Ena_2 = 1'b0;
      end
      CICLO_3: begin                    // Aux_D <= X^3
        Ena_1 = 1'b0;
      end
      CICLO_4: begin                    // Aux_D <= a3*X^3 ; Temp <= X^3
        Sel_1 = 1'b1; Sel_2 = 2'b01; Ena_1 = 1'b0; Load_Temp = 1'b1;
      end
      CICLO_5: begin                    // Aux_D <= Temp (X^3) ; Salida += a3*X^3
        Load = 1'b0; Ena_1 = 1'b0; Ena_2 = 1'b0;
      end
      CICLO_6: begin                    // Aux_D <= X^4
        Ena_1 = 1'b0;
      end
      CICLO_7: begin                    // Aux_D <= X^5
        Ena_1 = 1'b0;
      end
      CICLO_8: begin                    // Aux_D <= a5*X^5 ; Temp <= X^5
        Sel_1 = 1'b1; Sel_2 = 2'b10; Ena_1 = 1'b0; Load_Temp = 1'b1;
      end
      CICLO_9: begin                    // Aux_D <= Temp (X^5) ; Salida += a5*X^5
        Load = 1'b0; Ena_1 = 1'b0; Ena_2 = 1'b0;
      end
      CICLO_10: begin                   // Aux_D <= X^6
        Ena_1 = 1'b0;
      end
      CICLO_11: begin                   // Aux_D <= X^7
        Ena_1 = 1'b0;
      end
      CICLO_12: begin                   // Aux_D <= a7*X^7 ; Temp <= X^7
        Sel_1 = 1'b1; Sel_2 = 2'b11; Ena_1 = 1'b0; Load_Temp = 1'b1;
      end
      CICLO_13: begin                   // Aux_D <= X ; Salida += a7*X^7 ; Y <= resultado
        Start = 1'b0; Ena_1 = 1'b0; Ena_2 = 1'b0;
      end
      default: ;                        // ESPERA: valores por defecto
    endcase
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