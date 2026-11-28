// Faults (BUS-01, BUS-03, T24 on the SoC): soc_faults, and the routing scoreboard must have seen
// its error responses.
class soc_faults_test extends top_base_test;

  `uvm_component_utils(soc_faults_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_faults";
  endfunction

  function void check_end();
    if (cfg.gls) return;   // needs the monitors
    if (env.route_scb.errors_seen < 40) begin
      `uvm_error("FAULTS", $sformatf("only %0d accesses answered err", env.route_scb.errors_seen))
    end
    if (cfg.has_cosim && env.cosim.traps < 50) begin
      `uvm_error("FAULTS", $sformatf("only %0d exceptions compared with Spike", env.cosim.traps))
    end
  endfunction

endclass
