// T20: 1D/2D/3D addressing, stride relations, unaligned addr[3:0] and 4 KiB splitting (DMA-02).
class dma_addr_4k_test extends dma_base_test;

  `uvm_component_utils(dma_addr_4k_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task main();
    dma_addr_4k_vseq vseq = dma_addr_4k_vseq::type_id::create("vseq");
    vseq.start(env.vseqr);
  endtask

endclass
