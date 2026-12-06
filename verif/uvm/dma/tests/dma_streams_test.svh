// T21: 128->64 unpacking, odd 8B rows, FIFO full/backpressure, C gaps and beat bounding (DMA-03/04/10).
class dma_streams_test extends dma_base_test;

  `uvm_component_utils(dma_streams_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task main();
    dma_streams_vseq vseq = dma_streams_vseq::type_id::create("vseq");
    vseq.start(env.vseqr);
  endtask

endclass
