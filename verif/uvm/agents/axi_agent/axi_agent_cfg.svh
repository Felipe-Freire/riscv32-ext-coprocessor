class axi_agent_cfg extends uvm_object;

  virtual axi_if vif;

  `uvm_object_utils(axi_agent_cfg)

  function new(string name = "axi_agent_cfg");
    super.new(name);
  endfunction

endclass
