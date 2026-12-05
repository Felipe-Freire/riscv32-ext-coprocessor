// Random grant and response delays on the data port: the freeze path of the pipeline (EX waiting
// for a grant, MEM waiting for a response). Nothing the reference sees may change.

class core_stall_test extends core_base_test;

  `uvm_component_utils(core_stall_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    vseq.gnt_max  = 4;
    vseq.rsp_max  = 4;
    vseq.zero_pct = 25;
  endfunction

endclass
