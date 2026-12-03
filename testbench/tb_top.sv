// 1 ns es la unidad de tiempo: un #1 sin unidad significa esperar 1 ns.
// 1 ps es la precision con la que el simulador representa esos tiempos.
`timescale 1ns/1ps

// Aqui juntamos el reloj, las conexiones, el circuito y el bloque de pruebas. En la declaracion del modulo, #(...) es la lista de parametros configurables.
// parameter declara el parametro; time indica que guarda un tiempo.
// TIMEOUT es su nombre y 2 ms es el valor por defecto. Se lo pasamos al test para parar la simulacion si algo se queda colgado.
// Es un limite de seguridad: si las pruebas acaban antes, no esperamos los 2 ms.
module tb_top #(parameter time TIMEOUT = 2ms);

  // Permite usar los nombres del package sin escribir tanh_pkg:: cada vez.
  // :: indica a que package pertenecen y * permite acceder a todos sus nombres.
  import tanh_pkg::*;

  // Arrancamos el reloj en 0.
  logic Clk = 0;

  // # significa esperar.
  // always repite la instruccion y ~ invierte Clk: de 0 a 1 y de 1 a 0.
  // Esperamos la mitad del periodo e invertimos el reloj. Como PERIODO=1/frecuencia=1/20MHz=50 ns, cambiamos cada 25 ns.
  always #(PERIODO/2) Clk = ~Clk;

  // tanh_if es el tipo de interfaz; vif es el nombre que le hemos puesto aqui.El (Clk) conecta el reloj de arriba a su entrada. 
  // vif es como un grupo de cables: vif.X, vif.Y, vif.EnaData, vif.ResetN,
  // vif.DataValid y vif.Clk. El driver, el DUT y el monitor comparten esas señales.
  // Por ejemplo, el driver escribe vif.X y el DUT recibe ese mismo valor. Luego el DUT escribe vif.Y y el monitor lee el resultado de esa señal.
  tanh_if vif(Clk);

  // tanh_serie es el tipo de modulo y dut es el nombre de esta instancia,el circuito que vamos a comprobar.
  // El FRAC_AUX de la izquierda es su parametro; el de la derecha viene del package y vale 8. Asi usamos la misma precision en circuito y banco.
  tanh_serie #(.FRAC_AUX(FRAC_AUX)) dut(

    // En .puerto(conexion), a la izquierda va el puerto del circuito y a la derecha la señal que conectamos. Reloj, reset, X y EnaData son entradas.
    .Clk(Clk), .ResetN(vif.ResetN), .X(vif.X), .EnaData(vif.EnaData), .Y(vif.Y), .DataValid(vif.DataValid)
    // Conectamos estos seis puertos porque son los que tiene tanh_serie.
  );

  // Creamos el bloque de pruebas y lo llamamos test. Es un program. .TIMEOUT(TIMEOUT) conecta el parametro del test, a la izquierda, con el
  // valor del top, a la derecha.
  tanh_test #(.TIMEOUT(TIMEOUT)) test(

    // El vif de la izquierda es el puerto del test; el de la derecha es la interfaz que hemos creado arriba. El test recibe acceso a las mismas señales, no una copia independiente.
    .vif(vif),

    // Se declaran 4 conexiones que son condiciones que valen 0 o 1, revisar_aux dice si hay que revisar y aux_en_rango dice si el valor cabe.
    // Si revisar_aux=1 y aux_en_rango=0 hace fallar la asercion del test, porque toca guardar el valor y no cabe. Aqui conectamos las condiciones las aserciones estan en tanh_test.sv.
    // Revisamos Aux_D cuando estamos calculando y se va a cargar un valor.
    .revisar_aux(dut.estado != dut.ESPERA && !dut.Ena_1),

    // Aqui comparamos codigos enteros, que son los bits que guardara Aux_D.
    // No son directamente los valores reales: codigo = valor real * 2^F.
    // Primero obtenemos el codigo que vamos a guardar, antes de recortarlo: MuxEna1 >>> 14 desplaza 14 posiciones a la derecha conservando el signo.
    // Con FRAC_AUX=8, MuxEna1 tiene 22 bits fraccionarios y Aux_D tiene 8. Quitamos 22-8=14 bits fraccionarios para que tengan la misma escala.
    // Y calculamos los limites. Un registro de N bits con signo guarda codigos desde -2^(N-1) hasta 2^(N-1)-1. Uno de los N bits es el signo.
    // En Aux_D: N = 6+FRAC_AUX. Por eso N-1 = 6+FRAC_AUX-1 = 5+FRAC_AUX. De ahi sale el 5.
    // Con FRAC_AUX=8: N=14, N-1=13 y los codigos van de -8192 a 8191. 1 << (5+FRAC_AUX) calcula 2^(5+FRAC_AUX): con 8 da 1 << 13 = 8192.
    .aux_en_rango($signed(dut.MuxEna1 >>> 14) >= -(1 << (5+FRAC_AUX)) &&
                  $signed(dut.MuxEna1 >>> 14) < (1 << (5+FRAC_AUX))),

    // Lo mismo para Salida: revisamos cuando se va a escribir en ella.
    .revisar_salida(dut.estado != dut.ESPERA && !dut.Ena_2),

    // Salida es Q2.14: 2 bits enteros, contando el signo, y 14 fraccionarios. Son N=2+14=16 bits fijos. 
    // Como estos bits son fijos, minimo codigo = -2^(16-1) = -32768 y maximo codigo = 2^(16-1)-1 = 32767. No desplazamos Suma porque ya tiene 14 bits fraccionarios, como Salida.
    // Suma tiene mas bits totales: la comprobamos ANTES de guardar solo 16.
    .salida_en_rango($signed(dut.Suma) >= -32768 && $signed(dut.Suma) <= 32767)
  );

endmodule
