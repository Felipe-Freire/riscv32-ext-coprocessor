// Base of the virtual sequences of the core environment.

class core_base_vseq extends uvm_sequence;

  `uvm_object_utils(core_base_vseq)
  `uvm_declare_p_sequencer(core_vseqr)

  function new(string name = "core_base_vseq");
    super.new(name);
  endfunction

endclass
