// SYS-11 / CORE-20..22: Timer and external interrupts unmasked, masked, blocked by in-flight L2
// accesses, simultaneous MEIP + MTIP priority (MEI > MTI), and MRET immediate re-entry.
class soc_irq_stress_test extends top_base_test;

  `uvm_component_utils(soc_irq_stress_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_irq_stress";
  endfunction

  function void check_end();
    if (cfg.gls) return;
    if (env.irq_mon.taken_timer < 5) begin
      `uvm_error("IRQ_STRESS", $sformatf("only %0d timer interrupts taken, expected >= 5",
                                         env.irq_mon.taken_timer))
    end
    if (env.irq_mon.taken_external < 4) begin
      `uvm_error("IRQ_STRESS", $sformatf("only %0d external interrupts taken, expected >= 4",
                                         env.irq_mon.taken_external))
    end
    if (env.irq_mon.both_pending_taken < 1) begin
      `uvm_error("IRQ_STRESS", "simultaneous MEIP + MTIP pending condition was never observed")
    end
    if (env.irq_mon.mret_reenters < 1) begin
      `uvm_error("IRQ_STRESS", "MRET immediate re-entry for pending interrupt was never observed")
    end
  endfunction

endclass
