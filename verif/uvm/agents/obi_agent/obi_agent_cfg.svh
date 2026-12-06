// Configuration of the OBI agent.

class obi_agent_cfg extends uvm_object;

  virtual obi_if         vif;
  mem_model              mem;
  uvm_active_passive_enum is_active = UVM_ACTIVE;

  `uvm_object_utils(obi_agent_cfg)

  function new(string name = "obi_agent_cfg");
    super.new(name);
  endfunction

endclass
