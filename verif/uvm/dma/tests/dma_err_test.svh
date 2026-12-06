// T22: SLVERR / DECERR injection across all beat positions, isolation, IRQ & recovery (DMA-06/07).
class dma_err_test extends dma_base_test;

  `uvm_component_utils(dma_err_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task main();
    dma_err_vseq vseq = dma_err_vseq::type_id::create("vseq");
    vseq.start(env.vseqr);
  endtask

endclass
