// T32: co-simulation (SYS-06). Any program, with Spike in lock-step required; default soc_timer,
// which takes interrupts and reads MMIO. At least min_commits commits must have been compared.
class soc_cosim_test extends top_base_test;

  int unsigned min_commits = 100;

  `uvm_component_utils(soc_cosim_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    if (!cfg.has_cosim && !cfg.gls) `uvm_fatal("COSIM", "soc_cosim_test needs the co-simulation: drop +NO_COSIM")
  endfunction

  function void check_end();
    if (cfg.gls) return;   // needs the monitors
    if (env.cosim.records < min_commits) begin
      `uvm_error("COSIM", $sformatf("only %0d commits compared with Spike", env.cosim.records))
    end
  endfunction

endclass
