// T19b: Zero-length / zero-count starts (LEN=0, CNT1=0, CNT2=0) across all 3 channels (DMA-08).
class dma_zero_len_test extends dma_base_test;

  `uvm_component_utils(dma_zero_len_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task main();
    dma_zero_len_vseq vseq = dma_zero_len_vseq::type_id::create("vseq");
    vseq.start(env.vseqr);
  endtask

endclass
