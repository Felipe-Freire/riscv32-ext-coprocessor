// Passive AXI4 agent: a monitor on a port of the data bus.
class axi_agent extends uvm_agent;

  axi_agent_cfg cfg;
  axi_monitor   mon;

  `uvm_component_utils(axi_agent)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(axi_agent_cfg)::get(this, "", "cfg", cfg)) begin
      `uvm_fatal("CFG", "axi_agent_cfg not found in config_db")
    end
    mon     = axi_monitor::type_id::create("mon", this);
    mon.cfg = cfg;
  endfunction

endclass
