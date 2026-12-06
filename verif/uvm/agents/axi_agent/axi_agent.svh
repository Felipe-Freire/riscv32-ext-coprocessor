// AXI4 agent: passive monitor by default; adds axi_slave_driver when is_active == UVM_ACTIVE.
class axi_agent extends uvm_agent;

  axi_agent_cfg    cfg;
  axi_monitor      mon;
  axi_slave_driver slv;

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
    if (cfg.is_active == UVM_ACTIVE) begin
      slv     = axi_slave_driver::type_id::create("slv", this);
      slv.cfg = cfg;
    end
  endfunction

endclass
