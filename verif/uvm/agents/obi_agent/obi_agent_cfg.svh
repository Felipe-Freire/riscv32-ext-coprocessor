class obi_agent_cfg extends uvm_object;

  virtual obi_if vif;

  `uvm_object_utils(obi_agent_cfg)

  function new(string name = "obi_agent_cfg");
    super.new(name);
  endfunction

endclass
