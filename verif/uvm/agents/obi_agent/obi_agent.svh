// OBI agent: responder (driver and sequencer) when active, monitor always.

class obi_agent extends uvm_agent;

  obi_agent_cfg              cfg;
  obi_driver                 driver;
  uvm_sequencer #(obi_item)  sequencer;
  obi_monitor                monitor;

  `uvm_component_utils(obi_agent)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(obi_agent_cfg)::get(this, "", "cfg", cfg)) begin
      `uvm_fatal("CFG", "obi_agent_cfg not found in config_db")
    end
    monitor     = obi_monitor::type_id::create("monitor", this);
    monitor.cfg = cfg;
    if (cfg.is_active == UVM_ACTIVE) begin
      driver     = obi_driver::type_id::create("driver", this);
      driver.cfg = cfg;
      sequencer  = uvm_sequencer #(obi_item)::type_id::create("sequencer", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    if (cfg.is_active == UVM_ACTIVE) driver.seq_item_port.connect(sequencer.seq_item_export);
  endfunction

endclass
