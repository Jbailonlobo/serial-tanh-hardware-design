//============================================================================
// driver.svh  -  Driver: aplica estimulos al DUT a traves de la interfaz
//   X y EnaData se manejan con el clocking block drv_cb (2 ns tras el flanco,
//   el DUT los muestrea en el flanco siguiente). ResetN es asincrono y se
//   maneja directamente, entre flancos.
//============================================================================
class tanh_driver;

  virtual tanh_if vif;
  int n_enviadas = 0;

  function new(virtual tanh_if vif);
    this.vif = vif;
  endfunction

  // Valores iniciales en t = 0 (sin reset todavia)
  task init();
    vif.X       = '0;
    vif.EnaData = 1'b0;
    vif.ResetN  = 1'b1;
  endtask

  // Espera n flancos de reloj
  task esperar(int n);
    repeat (n) @(vif.drv_cb);
  endtask

  // Cambia X sin habilitar la lectura
  task poner_x(logic signed [15:0] x);
    vif.drv_cb.X <= x;
    tb_report::info("DRV", $sformatf("X = %0d (EnaData = 0)", x), 3);
  endtask

  // Pulso de EnaData de un ciclo con el dato x.
  // Debe llamarse sincronizado con drv_cb; vuelve en el flanco en el que el
  // DUT muestrea EnaData = 1 (flanco de captura si el circuito esta libre).
  task enviar(logic signed [15:0] x);
    vif.drv_cb.X       <= x;
    vif.drv_cb.EnaData <= 1'b1;
    @(vif.drv_cb);
    vif.drv_cb.EnaData <= 1'b0;
    n_enviadas++;
    tb_report::info("DRV", $sformatf("EnaData con X = %0d (%8.5f)", x, a_real(x)), 2);
  endtask

  // Envia una transaccion y espera hasta poder enviar la siguiente:
  // con espera = 0 la siguiente captura ocurre en el flanco LAT+1 (ritmo maximo)
  task enviar_tr(tanh_transaction tr);
    enviar(tr.x);
    esperar(LAT + tr.espera);
  endtask

  // Reset asincrono entre flancos con comprobacion inmediata (2 ns despues).
  //   desfase : tiempo tras el ultimo flanco en el que se activa ResetN
  //   flancos : flancos de reloj que permanece activo
  task reset_asincrono(int id, real desfase = T_CLK/4, int flancos = 1);
    #(desfase);
    vif.ResetN = 1'b0;
    tb_report::info("DRV", "ResetN = 0 (entre flancos)", 1);
    #2;
    tb_report::check(id, (vif.Y === 16'sd0) && (vif.DataValid === 1'b0), "DRV",
                     $sformatf("Reset asincrono: 2 ns despues Y = %0d, DataValid = %b (esperado 0, 0)",
                               vif.Y, vif.DataValid));
    repeat (flancos) @(posedge vif.Clk);
    #(T_CLK/4);
    vif.ResetN = 1'b1;
    tb_report::info("DRV", "ResetN = 1", 1);
    @(vif.drv_cb);
  endtask

endclass
