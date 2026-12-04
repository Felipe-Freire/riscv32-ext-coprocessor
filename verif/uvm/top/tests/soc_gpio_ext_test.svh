// SYS-14 / GPIO-01 / GPIO-02: Active asynchronous external GPIO input stimulus driven by
// top_gpio_ext_stim (instead of inverted loopback) verifying the 2-FF input synchronizer.
class soc_gpio_ext_test extends top_base_test;

  top_gpio_ext_stim gpio_stim;

  `uvm_component_utils(soc_gpio_ext_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_gpio_ext";
  endfunction

  task run_stimulus();
    gpio_stim = top_gpio_ext_stim::type_id::create("gpio_stim");
    gpio_stim.run(tb_vif);
    wait (1'b0);   // let wait_end() observe gpio_o[31] and finish cleanly
  endtask

  function void check_end();
    if (cfg.gls) return;
    if (env.gpio_mon.reads_in < 24) begin
      `uvm_error("GPIO_EXT", $sformatf("only %0d GPIO_IN reads observed, expected >= 24",
                                       env.gpio_mon.reads_in))
    end
  endfunction

endclass
