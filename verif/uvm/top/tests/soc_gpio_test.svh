// GPIO: soc_gpio, with gpio_i = ~gpio_o (the default loopback of tb_top).
class soc_gpio_test extends top_base_test;

  `uvm_component_utils(soc_gpio_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_gpio";
  endfunction

endclass
