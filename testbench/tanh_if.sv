// 1 ns es la unidad de tiempo: un #1 sin unidad significa esperar 1 ns.
// 1 ps es la precision con la que el simulador representa esos tiempos.
`timescale 1ns/1ps

// Una interface agrupa las senales que comparten el circuito y el banco de pruebas. 
// Aqui separamos esas conexiones porque el banco tiene driver, monitor y test.
// tanh_if es el TIPO de interfaz. En tb_top, tanh_if vif(Clk); crea una instancia llamada vif y conecta el reloj externo a su entrada Clk.
// Driver, circuito y monitor acceden a las mismas señales, no a copias. Esta instancia contiene las senales que van cambiando durante la simulacion.
interface tanh_if(input logic Clk);
  
  // Clk es un unico bit y llega desde tb_top.

  // Reset activo a cero: ResetN=0 reinicia el circuito y ResetN=1 lo libera. 
  logic ResetN = 1'b1;

  // Habilitacion de entrada: el banco la activa para solicitar la captura de X. Empieza en 0 para no pedir una captura al comenzar la simulacion.
  logic EnaData = 1'b0;

  // Se inicializa la entrada del circuito. Con [15:0] declara 16 bits y se interpreta con signo. 
  logic signed [15:0] X = '0;

  // El resultado del circuito, tambien tiene 16 bits con signo.
  logic signed [15:0] Y;

  // El circuito activa esta señal para avisar de que Y contiene un resultado valido.
  logic DataValid;

  // Estos dos int guardan informacion de las pruebas, test_id guarda el numero de la prueba actual: si vale 3, estamos en el test 3. Permite indicar a que 
  // prueba pertenece un error y contabilizarlo. Empieza en 7 porque primero comprobamos el reset inicial, y esa comprobacion pertenece al test 7, dedicado al reset.
  // Despues se ejecutan test01, test02, ..., test09. Cada uno llama a iniciar(id, nombre), que hace vif.test_id = id en tanh_test.sv.
  int test_id = 7;

  // tanh_test escribe aqui el recuento final de fallos. El script de QuestaSim lo consulta para conocer el resultado. -1 indica que aun no se ha escrito
  // ese recuento; 0 indicara que la ejecucion termino sin fallos contabilizados.
  int total_fallos = -1;

endinterface
