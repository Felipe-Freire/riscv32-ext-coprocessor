// Configuration of the OBI agent. Defaults to passive (monitor only); set is_active = UVM_ACTIVE
// and supply mem to enable the responder driver and sequencer.
class obi_agent_cfg extends uvm_object;

  virtual obi_if          vif;
  mem_model               mem;
  uvm_active_passive_enum is_active         = UVM_PASSIVE;
  bit                     check_idle_at_end = 1'b1;

  `uvm_object_utils(obi_agent_cfg)

  function new(string name = "obi_agent_cfg");
    super.new(name);
  endfunction

endclass
