// Timer (TMR-01, TMR-02, CORE-20 on the SoC): soc_timer, with exactly one timer interrupt.
class soc_timer_test extends top_base_test;

  `uvm_component_utils(soc_timer_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_timer";
  endfunction

  function void check_end();
    if (cfg.gls) return;   // needs the monitors
    if (env.irq_mon.taken_timer != 1) begin
      `uvm_error("TIMER", $sformatf("%0d timer interrupts taken, expected 1", env.irq_mon.taken_timer))
    end
  endfunction

endclass
