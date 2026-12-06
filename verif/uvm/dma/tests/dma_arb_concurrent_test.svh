// T21b: Simultaneous 2- and 3-channel traffic, AR round-robin arbitration & R interleaving (DMA-05/10).
class dma_arb_concurrent_test extends dma_base_test;

  `uvm_component_utils(dma_arb_concurrent_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task main();
    dma_arb_concurrent_vseq vseq = dma_arb_concurrent_vseq::type_id::create("vseq");
    vseq.start(env.vseqr);
  endtask

endclass
