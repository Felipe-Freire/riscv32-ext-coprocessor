// SYS-13 / BUS-04: Cross-bank DMA split reads (A in Bank 0 + B in Bank 1 and mirror) and
// same-bank DMA read/write collisions (all 3 buffers in Bank 0, then all 3 in Bank 1) with
// concurrent core traffic on both banks. Exercises dual-bank R-channel arbitration backpressure
// (l2_axi[0..1] r_hold) and single-port SRAM read/write W-channel backpressure (l2_axi[0..1]
// w_hold) across both L2 banks.
class soc_l2_bank_stress_test extends top_base_test;

  `uvm_component_utils(soc_l2_bank_stress_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_l2_bank_stress";
  endfunction

  function void prepare();
    write_args(0, 0, 0, 0, $urandom());
  endfunction

  function void check_end();
    if (cfg.gls) return;
    if (env.cop_scb.jobs != 4) begin
      `uvm_error("L2_STRESS", $sformatf("%0d coprocessor jobs checked, expected 4",
                                        env.cop_scb.jobs))
    end
  endfunction

  function void sample_sys();
    real ratio = (tb_vif.sys_period > 0) ? (tb_vif.acc_period / tb_vif.sys_period) : 1.0;
    bit  has_ov = (env.dma_scb != null) && (env.dma_scb.overlap_same + env.dma_scb.overlap_diff > 0);
    env.cov.sample(cfg.prog_name, 1'b0, 1'b0, has_ov, env.cop_scb.jobs,
                   1'b0, 1'b0, 1'b0, 1'b0, 1'b0, ratio);
  endfunction

endclass
