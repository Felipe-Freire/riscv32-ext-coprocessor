// Configuration of the interrupt agent.

class irq_agent_cfg extends uvm_object;

  virtual irq_if vif;

  // A line held until acknowledged is dropped anyway after this many cycles, so a program that
  // never enables interrupts cannot stall the sequence forever.
  int unsigned   max_hold = 5000;

  `uvm_object_utils(irq_agent_cfg)

  function new(string name = "irq_agent_cfg");
    super.new(name);
  endfunction

endclass
