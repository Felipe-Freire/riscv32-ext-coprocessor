// T23d: Targeted and randomized asynchronous mid-operation resets across all DMA FSMs (DMA-09).
class dma_reset_test extends dma_base_test;

  `uvm_component_utils(dma_reset_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task main();
    dma_reset_vseq vseq = dma_reset_vseq::type_id::create("vseq");
    vseq.num_rand_resets = plusarg_jobs(6);
    vseq.start(env.vseqr);
  endtask

endclass
