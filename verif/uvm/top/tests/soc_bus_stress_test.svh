// SYS-13 / BUS-01..03 / COP-01: Byte/halfword/word accesses across D-TCM, all 4 L2 lanes of both
// banks, all 4 peripherals, SLVERR on every peripheral (read and write), DECERR, unmapped faults,
// and direct back-to-back target transitions (closing cg_bus and cg_obi).
class soc_bus_stress_test extends top_base_test;

  `uvm_component_utils(soc_bus_stress_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_bus_stress";
  endfunction

  function void check_end();
    if (cfg.gls) return;
    if (env.route_scb.errors_seen < 13) begin
      `uvm_error("BUS_STRESS", $sformatf("only %0d bus errors observed, expected >= 13",
                                         env.route_scb.errors_seen))
    end
    if (env.route_scb.accesses[RtTimer] == 0 || env.route_scb.accesses[RtDma] == 0 ||
        env.route_scb.accesses[RtCoproc] == 0 || env.route_scb.accesses[RtGpio] == 0 ||
        env.route_scb.accesses[RtL2] == 0 || env.route_scb.accesses[RtDtcm] == 0) begin
      `uvm_error("BUS_STRESS", "one or more valid bus targets saw zero accesses")
    end
  endfunction

endclass
