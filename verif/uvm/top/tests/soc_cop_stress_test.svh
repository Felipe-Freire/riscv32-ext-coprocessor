// SYS-12 / SYS-13 / COP-02..08: Back-to-back varied-dimension matmul jobs covering the full 3x3
// tile grid and K bins (1, short, mid, long, and +BIG_K -> 65535), early A/B streams before START,
// coprocessor register accesses/writes while BUSY, and L2 Bank 1 contention for C backpressure.
class soc_cop_stress_test extends top_base_test;

  bit big_k;

  `uvm_component_utils(soc_cop_stress_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_cop_stress";
    big_k = $test$plusargs("BIG_K");
  endfunction

  function void prepare();
    write_args(0, 0, 0, big_k ? 32'h1 : 32'h0, $urandom());
  endfunction

  function void check_end();
    int unsigned exp_jobs = big_k ? 18 : 17;
    if (cfg.gls) return;
    if (env.cop_scb.jobs != exp_jobs) begin
      `uvm_error("COP_STRESS", $sformatf("%0d coprocessor jobs checked, expected %0d",
                                         env.cop_scb.jobs, exp_jobs))
    end
  endfunction

  function void sample_sys();
    real ratio = (tb_vif.sys_period > 0) ? (tb_vif.acc_period / tb_vif.sys_period) : 1.0;
    bit  has_ov = (env.dma_scb != null) && (env.dma_scb.overlap_same + env.dma_scb.overlap_diff > 0);
    env.cov.sample(cfg.prog_name, 1'b0, 1'b0, has_ov, env.cop_scb.jobs,
                   1'b0, 1'b0, 1'b0, 1'b1, 1'b0, ratio);
  endfunction

endclass
