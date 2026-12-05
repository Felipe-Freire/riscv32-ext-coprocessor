// Virtual sequencer: the data port responder and the interrupt lines.

class core_vseqr extends uvm_sequencer;

  uvm_sequencer #(obi_item) obi_sqr;
  uvm_sequencer #(irq_item) irq_sqr;

  `uvm_component_utils(core_vseqr)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

endclass
