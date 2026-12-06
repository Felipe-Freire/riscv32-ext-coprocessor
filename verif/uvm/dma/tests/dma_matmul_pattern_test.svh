// T23b: SoC matrix-tiling descriptors (single, row, col, grid, odd K) across Ch0/Ch1/Ch2.
class dma_matmul_pattern_test extends dma_base_test;

  `uvm_component_utils(dma_matmul_pattern_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task main();
    dma_matmul_vseq vseq = dma_matmul_vseq::type_id::create("vseq");
    vseq.start(env.vseqr);
  endtask

endclass
