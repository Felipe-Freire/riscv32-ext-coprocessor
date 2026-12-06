// T31: the core on the L2 during a job (SYS-05, BUS-04): soc_concurrent, waiting by polling or by
// interrupt at random. The program leaves in result[1] how many accesses it made meanwhile.
class soc_concurrent_test extends soc_watchdog_test;

  `uvm_component_utils(soc_concurrent_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    int unsigned mode_arg;
    required_prog = "soc_concurrent";
    pick_dims();
    if ($value$plusargs("MODE=%d", mode_arg)) irq_mode = (mode_arg != 0);
    else                                      irq_mode = $urandom_range(1);
  endfunction

  function void prepare();
    write_args(m, n, k, irq_mode ? 1 : 0, seed);
    `uvm_info("CONCURRENT", $sformatf("M = %0d, N = %0d, K = %0d, %s", m, n, k,
                                      irq_mode ? "interrupt" : "polling"), UVM_LOW)
  endfunction

  function void check_end();
    read_matrices();
    check_c();
    check_jobs(1);
    if (read_result(1) == 0) `uvm_error("CONCURRENT", "the core made no access during the job")
    else `uvm_info("CONCURRENT", $sformatf("%0d core accesses during the job", read_result(1)), UVM_LOW)
  endfunction

  function void sample_sys();
    real ratio = (tb_vif.sys_period > 0) ? (tb_vif.acc_period / tb_vif.sys_period) : 1.0;
    env.cov.sample(cfg.prog_name, irq_mode, 1'b0, read_result(1) != 0, env.cop_scb.jobs,
                   1'b0, 1'b0, 1'b0, 1'b0, 1'b0, ratio);
  endfunction

endclass
