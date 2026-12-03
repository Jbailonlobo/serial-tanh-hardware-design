// 1 ns es la unidad de tiempo: un #1 sin unidad significa esperar 1 ns.
// 1 ps es la precision con la que el simulador representa esos tiempos.
`timescale 1ns/1ps

// En este archivo se define la arquitectura serie de la tanh(X) con cuatro terminos,donde se reutiliza un multiplicador y un sumador.
// El control se implementa con una maquina de estados formada por ESPERA y 13 estados de calculo, CICLO_1 a CICLO_13, uno por ciclo de reloj.
// En ESPERA se acepta X y se inicializan los registros cuando EnaData esta activo. Cada estado de calculo selecciona los operandos y habilita los registros
// necesarios para generar las potencias, aplicar los coeficientes y sumar.
// Temp guarda las potencias que se necesitan en calculos posteriores. En CICLO_13 se acumula el ultimo termino, se actualiza Y y se activa DataValid.
// Las operaciones de cada estado se registran en el siguiente flanco de subida.
// Formatos de punto fijo: X, Salida e Y en Q2.14; Aux_D y Temp en Q6.8 por defecto. Los coeficientes a3, a5 y a7 se cuantizan en Q1.7 mediante floor(a*128).

module tanh_serie #(
  parameter int FRAC_AUX = 8 // precision Q6.8 de la arquitectura original
)(
  input  logic Clk,
  input  logic ResetN,
  input  logic signed [15:0] X,
  input  logic EnaData,
  output logic signed [15:0] Y,
  output logic DataValid
);
  localparam int W_AUX  = 6 + FRAC_AUX; // Bits totales de Aux_D y Temp. Total bits = 6 + 8 = 14.
  localparam int W_PROD = W_AUX + 16; // Bits del producto de Aux_D por X_reg o por un coeficiente. Total bits 14 + 16 = 30 bits.

  // Ampliacion de los coeficientes de Q1.7 a Q2.14. Como pasamos de 7 a 14, 14 - 7 = 7, entonces multiplicamos el coeficiente por 2⁷, excepto el UNO que ya
  // viene en formato Q2.14 entonces se representa como 1 * 2¹⁴ = 16384.
  localparam logic signed [15:0] UNO = 16'sd16384;
  localparam logic signed [15:0] A3  = -16'sd5504;
  localparam logic signed [15:0] A5  = 16'sd2176;
  localparam logic signed [15:0] A7  = -16'sd896;


  // Definimos los 14 estados: uno de espera y 13 de calculo.
  // Se utilizan 4 bits porque permiten representar hasta 16 estados.
  typedef enum logic [3:0] {
    ESPERA, CICLO_1, CICLO_2, CICLO_3, CICLO_4, CICLO_5,
    CICLO_6, CICLO_7, CICLO_8, CICLO_9, CICLO_10,
    CICLO_11, CICLO_12, CICLO_13
  } estado_t;

  // Declaramos el estado actual y el siguiente estado.
  estado_t estado, siguiente;

// Señales de control para seleccionar operandos y habilitar registros.
  logic Start, Load, Ena_1, Ena_2, Load_Temp, Sel_1;
  logic [1:0] Sel_2;
  logic Captura, Fin;

  // Registro de entrada, acumulador, coeficiente y segundo operando del multiplicador.
  logic signed [15:0] X_reg, Salida, Coeficiente, OpB;

  // Registros para conservar los resultados intermedios.
  logic signed [W_AUX-1:0] Aux_D, Temp;

  // Señales del producto y de los operandos ampliados para alinear sus formatos.
  logic signed [W_PROD-1:0] Producto, X_ampliada, Temp_ampliado;
  logic signed [W_PROD-1:0] Aux_ampliado, MuxStart, MuxLoad, MuxEna1;

  // Operandos del sumador en Q6.14 y resultado con un bit adicional en Q7.14.
  logic signed [19:0] Aux_suma, Salida_suma;
  logic signed [20:0] Suma;

  // Captura se activa cuando llega una peticion estando en ESPERA.
  assign Captura = (estado == ESPERA) && EnaData;

  // Fin se activa durante el ultimo estado de calculo.
  assign Fin = (estado == CICLO_13);

  // Definimos el orden de los estados. En ESPERA se mantiene esperando hasta que EnaData vale 1 y en ese momento recorre CICLO_1 hasta CICLO_13 y vuelve a ESPERA.
  // El cambio de estado se realiza en el siguiente flanco de subida del reloj.
  always_comb begin
    siguiente = estado;
    case (estado)
      ESPERA:   if (EnaData) siguiente = CICLO_1;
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
  end

  // Inicializamos los valores por defecto para conservar registros. Ena_1 y Ena_2 activos a cero.
  // Definimos las señales de control de cada estado para seleccionar las operaciones y los datos que se guardan en los registros.
  // CICLO_1 carga X en Aux_D. CICLO_2 suma ese X anterior y calcula X^2 a la vez.
  always_comb begin
    Start = 1'b1;
    Load = 1'b1;
    Ena_1 = 1'b1;
    Ena_2 = 1'b1;
    Load_Temp = 1'b0;
    Sel_1 = 1'b0;
    Sel_2 = 2'b00;
    case (estado)
      CICLO_1: begin
        Start = 1'b0; Ena_1 = 1'b0;
      end
      CICLO_2: begin
        Ena_1 = 1'b0; Ena_2 = 1'b0;
      end
      CICLO_3, CICLO_6, CICLO_7, CICLO_10, CICLO_11:
        Ena_1 = 1'b0;
      CICLO_4: begin
        Sel_1 = 1'b1; Sel_2 = 2'b01; Ena_1 = 1'b0; Load_Temp = 1'b1;
      end
      CICLO_8: begin
        Sel_1 = 1'b1; Sel_2 = 2'b10; Ena_1 = 1'b0; Load_Temp = 1'b1;
      end
      CICLO_12: begin
        Sel_1 = 1'b1; Sel_2 = 2'b11; Ena_1 = 1'b0; Load_Temp = 1'b1;
      end
      CICLO_5, CICLO_9: begin
        Load = 1'b0; Ena_1 = 1'b0; Ena_2 = 1'b0;
      end
      CICLO_13: begin
        Start = 1'b0; Ena_1 = 1'b0; Ena_2 = 1'b0;
      end
      default: ;
    endcase
  end

// Seleccionamos el coeficiente segun la senal de control Sel_2. La seleccion se actualiza sin esperar a un flanco del reloj.
  always_comb begin
    case (Sel_2)
      2'b00: Coeficiente = UNO;
      2'b01: Coeficiente = A3;
      2'b10: Coeficiente = A5;
      2'b11: Coeficiente = A7;
      default: Coeficiente = UNO;
    endcase
  end

  // Elegimos el segundo operando, un coeficiente si Sel_1=1, o la entrada X almacenada si Sel_1=0.
  assign OpB = Sel_1 ? Coeficiente : X_reg;

  // Multiplicamos el valor de Aux_D por el operando seleccionado.
  assign Producto = Aux_D * OpB;

  // Producto tiene 22 bits fraccionarios: 8 de Aux_D + 14 del otro operando.
  // Antes de seleccionar entre Producto y los otros datos, los expresamos todos con el mismo formato para que el multiplexor pueda seleccionar cualquiera de los 
  // dos sin cambiar su interpretacion.

  // X_reg esta en Q2.14 y tiene 16 bits. Primero lo ampliamos a 30 bits repitiendo el signo por la izquierda y queda en Q16.14, conservando el mismo valor.
  // Despues desplazamos 8 posiciones a la izquierda y lo interpretamos como Q8.22: 8 bits de parte entera, incluido el signo, y 22 fraccionarios.
  assign X_ampliada = W_PROD'(X_reg) <<< FRAC_AUX;

  // Temp esta en Q6.8 y tiene 14 bits. Primero lo ampliamos a 30 bits repitiendo el signo por la izquierda: queda en Q22.8, conservando el mismo valor.
  // Despues desplazamos 14 posiciones a la izquierda y lo interpretamos como Q8.22: 8 bits de parte entera, incluido el signo, y 22 fraccionarios.
  // Esta conversion se hace antes del multiplexor MuxLoad para que Temp tenga el mismo tamaño y formato que el dato que llega de MuxStart.
  assign Temp_ampliado = W_PROD'(Temp) <<< 14;

  // Aux_ampliado entra al multiplexor controlado por Ena_1. Su otra entrada viene de MuxLoad, que tiene formato Q8.22 y 30 bits.
  // Por eso convertimos tambien Aux_D a ese tamaño y formato. Aux_D parte de Q6.8, primero lo ampliamos a 30 bits repitiendo el signo,
  // quedando en Q22.8. Despues desplazamos 14 posiciones a la izquierda y lo interpretamos como Q8.22, conservando el valor representado.
  assign Aux_ampliado = W_PROD'(Aux_D) <<< 14;

  // Primer multiplexor: seleccionamos el resultado de la multiplicacion si Start=1, o la entrada X ampliada si Start=0. Ambos datos ya tienen 30 bits y formato Q8.22.
  assign MuxStart = Start ? Producto : X_ampliada;

  // Segundo multiplexor: seleccionamos el dato de MuxStart si Load=1, o la potencia guardada en Temp si Load=0.
  // Ambos datos ya estan en Q8.22, por lo que podemos elegir entre ellos manteniendo la misma forma de interpretar el resultado.
  assign MuxLoad = Load ? MuxStart : Temp_ampliado;

  // Tercer multiplexor: si Ena_1=1, seleccionamos el valor actual de Aux_D ampliado para conservarlo, si Ena_1=0, seleccionamos el dato de MuxLoad.
  // Ambos datos tienen 30 bits y formato Q8.22. El resultado se convierte de nuevo al formato de Aux_D antes de guardarlo.
  assign MuxEna1 = Ena_1 ? Aux_ampliado : MuxLoad;

  // Aux_D entra al sumador junto con Salida, que tiene 14 bits fraccionarios. Por eso convertimos Aux_D de Q6.8 a Q6.14. Primero lo ampliamos de 14 a 20 bits 
  // repitiendo el signo por la izquierda: queda en Q12.8, conservando el valor. Despues desplazamos 14-8=6 posiciones a la izquierda y lo interpretamos
  // como Q6.14: 6 bits enteros, incluido el signo, y 14 fraccionarios.  
  assign Aux_suma = 20'(Aux_D) <<< (14 - FRAC_AUX);

  // Salida esta en Q2.14 y tiene 16 bits. La ampliamos a 20 bits repitiendo el signo por la izquierda: queda en Q6.14, con el mismo tamaño y formato que Aux_suma.
  // Aqui no desplazamos porque ya tiene 14 bits fraccionarios.
  assign Salida_suma = 20'(Salida);

  // Sumamos Aux_suma y Salida_suma, ambos en Q6.14, 20 bits totales. Antes de sumar, ampliamos cada operando a 21 bits repitiendo el signo.
  // Ese bit adicional permite guardar una suma que necesite un bit entero mas. El resultado queda en Q7.14: 7 bits enteros, incluido el signo, y los mismos 14 bits fraccionarios.
  assign Suma = 21'(Aux_suma) + 21'(Salida_suma);

  // Este bloque se ejecuta en cada flanco de subida de Clk o cuando ResetN pasa de 1 a 0. Ya que guarda los datos en los registros y actualiza el estado.
  always_ff @(posedge Clk or negedge ResetN) begin

    // Si ResetN=0, reiniciamos inmediatamente el circuito,
    // sin esperar al siguiente flanco del reloj.
    if (!ResetN) begin
      estado <= ESPERA;     // Volvemos al estado de espera.
      X_reg <= '0;          // '0 pone a cero todos los bits del registro.
      Aux_D <= '0;
      Temp <= '0;
      Salida <= '0;
      Y <= '0;
      DataValid <= 1'b0;    // No hay un resultado valido.

    end else begin
      // En cada flanco de subida, pasamos al estado siguiente.
      estado <= siguiente;

      // DataValid vale 1 al terminar CICLO_13, cuando Fin esta activo.
      // En el siguiente flanco vuelve a 0.
      DataValid <= Fin;

      // Si estamos en ESPERA y EnaData=1, guardamos la nueva entrada y ponemos a cero los registros utilizados para el calculo.
      if (Captura) begin
        X_reg <= X;
        Aux_D <= '0;
        Temp <= '0;
        Salida <= '0;

      end else begin
        // Guardamos en Aux_D el dato seleccionado por los multiplexores. MuxEna1 esta en Q8.22 y tiene 30 bits. Desplazamos 14 posiciones a la derecha conservando el signo:
        // descartamos 14 bits fraccionarios y quedan 8. Despues ajustamos a W_AUX bits quedandonos con los 14 bits menos significativos, por lo que Aux_D vuelve a quedar en Q6.8.
        Aux_D <= W_AUX'(MuxEna1 >>> 14);

        // Si Load_Temp=1, guardamos en Temp el valor que tenia Aux_D antes de este flanco. Asi conservamos la potencia mientras
        // Aux_D se actualiza con el resultado de multiplicarla por el coeficiente.
        if (Load_Temp) Temp <= Aux_D;

        // Si Ena_2=0, actualizamos el acumulador con la suma. Seleccionamos los 16 bits inferiores para pasar de Q7.14 a Q2.14, manteniendo los 14 bits fraccionarios.
        // Si Ena_2=1, Salida conserva su valor.
        if (!Ena_2) Salida <= Suma[15:0];
      end

      // Al terminar CICLO_13, guardamos el resultado final en Y, en Q2.14. Usamos Suma directamente porque Salida se actualiza en este mismo flanco: leer Salida 
      // aqui daria el valor anterior a la ultima suma. Mientras Fin=0, Y conserva el ultimo resultado.
      if (Fin) Y <= Suma[15:0];
    end
  end
endmodule