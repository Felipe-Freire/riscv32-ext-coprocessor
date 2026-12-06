// SYS-10 / COP-09 / CORE-01: Asynchronous mid-operation reset while core, DMA and coprocessor
// are active, followed by clean Boot ROM reboot, peripheral reset verification, and an
// interrupt-driven 16x16x16 matmul with Spike recreated in lock-step.
// Plusargs: +RST_DELAY=<cycles> (default random 15..250 busy cycles).
class soc_reset_test extends top_base_test;

  top_mid_reset_stim rst_stim;

  `uvm_component_utils(soc_reset_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_reset";
  endfunction

  function void prepare();
    // Initialize the L2 sentinel word to 0 so the first pass never reads X from SRAM.
    cfg.l2.write_word(32'h2000_7FF0, 32'h0);
  endfunction

  task run_stimulus();
    int unsigned d;
    rst_stim = top_mid_reset_stim::type_id::create("rst_stim");
    if ($value$plusargs("RST_DELAY=%d", d)) rst_stim.delay_cycles = d;
    else                                    rst_stim.delay_cycles = $urandom_range(15, 250);
    rst_stim.run(tb_vif, cfg.gls);
    wait (1'b0);   // keep alive until wait_end() finishes
  endtask

  function void check_end();
    if (rst_stim == null || !rst_stim.triggered) begin
      `uvm_error("RESET", "mid-operation reset stimulus never triggered")
    end
    if (cfg.gls) return;
    if (env.cop_scb.jobs != 1) begin
      `uvm_error("RESET", $sformatf("%0d post-reset jobs checked, expected 1", env.cop_scb.jobs))
    end
    if (cfg.has_cosim && env.cosim.resets < 1) begin
      `uvm_error("RESET", "Spike co-simulation did not reinitialize across the mid-run reset")
    end
  endfunction

  function void sample_sys();
    real ratio = (tb_vif.sys_period > 0) ? (tb_vif.acc_period / tb_vif.sys_period) : 1.0;
    env.cov.sample(cfg.prog_name, 1'b1, 1'b0, 1'b0, env.cop_scb.jobs,
                   1'b0, (rst_stim != null && rst_stim.triggered), 1'b0, 1'b0, 1'b0, ratio);
  endfunction

endclass
