// T23c: Constrained-random 3-channel DMA stress test (+JOBS=<n>, +RAND_ZERO=1).
class dma_rand_test extends dma_base_test;

  `uvm_component_utils(dma_rand_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task main();
    dma_rand_vseq vseq = dma_rand_vseq::type_id::create("vseq");
    int unsigned rz = 0;
    vseq.num_jobs = plusarg_jobs(25);
    if ($value$plusargs("RAND_ZERO=%d", rz)) vseq.allow_zero = (rz != 0);
    vseq.start(env.vseqr);
  endtask

endclass
