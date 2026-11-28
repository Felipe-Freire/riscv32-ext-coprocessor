// Passive OBI agent: a monitor on a data port. (The ports of the SoC are driven by the core and by
// the demux; a unit testbench that needs a master has its own driver.)
class obi_agent extends uvm_agent;

  obi_agent_cfg cfg;
  obi_monitor   mon;

  `uvm_component_utils(obi_agent)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(obi_agent_cfg)::get(this, "", "cfg", cfg)) begin
      `uvm_fatal("CFG", "obi_agent_cfg not found in config_db")
    end
    mon     = obi_monitor::type_id::create("mon", this);
    mon.cfg = cfg;
  endfunction

endclass
