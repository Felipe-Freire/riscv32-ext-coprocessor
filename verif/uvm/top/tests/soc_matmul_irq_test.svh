class soc_matmul_irq_test extends soc_matmul_poll_test;

  `uvm_component_utils(soc_matmul_irq_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    irq_mode = 1'b1;
  endfunction

endclass
