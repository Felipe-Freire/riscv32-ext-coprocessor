// T19: AXI4-Lite register map, WSTRB, SLVERR, BUSY write-ignore, W1C, IRQ_EN toggle and race.
class dma_regs_test extends dma_base_test;

  `uvm_component_utils(dma_regs_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task main();
    dma_regs_vseq vseq = dma_regs_vseq::type_id::create("vseq");
    vseq.start(env.vseqr);
  endtask

endclass
