// Configuration of the instruction port agent: the memory it serves and the fetch errors it injects.

class ibus_agent_cfg extends uvm_object;

  virtual ibus_if vif;
  mem_model       mem;

  // Injected access faults, per thousand fetches inside the memory. A fetch outside it always
  // faults. Fetches in [no_err_lo[i], no_err_hi[i]) never get an injected fault: the trap handler,
  // which would lose the first fault's mepc if it faulted itself.
  int unsigned    err_permille = 0;
  bit [31:0]      no_err_lo[$];
  bit [31:0]      no_err_hi[$];

  `uvm_object_utils(ibus_agent_cfg)

  function new(string name = "ibus_agent_cfg");
    super.new(name);
  endfunction

  function bit err_allowed(bit [31:0] addr);
    foreach (no_err_lo[i]) begin
      if (addr >= no_err_lo[i] && addr < no_err_hi[i]) return 1'b0;
    end
    return 1'b1;
  endfunction

endclass
