// T30: the timer as a watchdog (SYS-04, TMR-02): soc_watchdog stalls a job on purpose, the timer
// interrupts the wait, the program recovers it and runs a correct one after.
class soc_watchdog_test extends soc_matmul_base_test;

  `uvm_component_utils(soc_watchdog_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_watchdog";
    pick_dims(16);
  endfunction

  function void prepare();
    // The program fills A and B from seed itself; the test checks C from what it reads back.
    write_args(m, n, k, 0, seed);
    `uvm_info("WATCHDOG", $sformatf("M = %0d, N = %0d, K = %0d", m, n, k), UVM_LOW)
  endfunction

  function void check_end();
    read_matrices();
    check_c();
    check_jobs(2);
    if (cfg.gls) return;   // the interrupt monitor is not there at gate level
    if (env.irq_mon.taken_timer < 1) `uvm_error("WATCHDOG", "the watchdog never fired")
    if (env.irq_mon.taken_external != 1) begin
      `uvm_error("WATCHDOG", $sformatf("%0d external interrupts, expected 1 (the last job)",
                                       env.irq_mon.taken_external))
    end
  endfunction

  // A and B as the program wrote them, from L2.
  function void read_matrices();
    a = new[m * k];
    b = new[k * n];
    for (int i = 0; i < m; i++) begin
      for (int kk = 0; kk < k; kk++) begin
        bit [31:0] ad = 32'h2000_0000 + 8 * k * (i / 8) + 8 * kk + i % 8;
        a[i * k + kk] = l2_read_word(ad) >> (8 * ad[1:0]);
      end
    end
    for (int kk = 0; kk < k; kk++) begin
      for (int j = 0; j < n; j++) begin
        bit [31:0] ad = 32'h2000_4000 + 8 * k * (j / 8) + 8 * kk + j % 8;
        b[kk * n + j] = l2_read_word(ad) >> (8 * ad[1:0]);
      end
    end
  endfunction

  function void sample_sys();
    real ratio = (tb_vif.sys_period > 0) ? (tb_vif.acc_period / tb_vif.sys_period) : 1.0;
    env.cov.sample(cfg.prog_name, 1'b1, env.irq_mon.taken_timer != 0, 1'b0, env.cop_scb.jobs,
                   1'b0, 1'b0, 1'b0, 1'b0, env.irq_mon.both_pending_taken > 0, ratio);
  endfunction

endclass
