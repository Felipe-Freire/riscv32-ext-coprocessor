// T28 / T29: one or more multiplications, waiting by polling (SYS-02) or by the DMA interrupt
// (SYS-03, DMA-06, CORE-20).
class soc_matmul_poll_test extends soc_matmul_base_test;

  `uvm_component_utils(soc_matmul_poll_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_matmul";
    pick_dims();
  endfunction

  function void prepare();
    write_matrices();
    write_args(m, n, k, irq_mode ? 1 : 0, seed, jobs);
    `uvm_info("MATMUL", $sformatf("C = A * B, M = %0d, N = %0d, K = %0d, %0d job(s), %s", m, n, k,
                                  jobs, irq_mode ? "interrupt" : "polling"), UVM_LOW)
  endfunction

  function void check_end();
    check_c();
    check_jobs(jobs);
    if (irq_mode && !cfg.gls && env.irq_mon.taken_external != jobs) begin
      `uvm_error("MATMUL", $sformatf("%0d external interrupts, expected %0d",
                                     env.irq_mon.taken_external, jobs))
    end
    `uvm_info("MATMUL", $sformatf("last job: %0d cycles", read_result(0)), UVM_LOW)
  endfunction

  function void sample_sys();
    real ratio = (tb_vif.sys_period > 0) ? (tb_vif.acc_period / tb_vif.sys_period) : 1.0;
    env.cov.sample(cfg.prog_name, irq_mode, 1'b0, 1'b0, env.cop_scb.jobs,
                   1'b0, 1'b0, 1'b0, 1'b0, 1'b0, ratio);
  endfunction

endclass
