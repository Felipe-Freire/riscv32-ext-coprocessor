// OBI agent: passive monitor by default; responder (driver and sequencer) when UVM_ACTIVE.
class obi_agent extends uvm_agent;

  obi_agent_cfg             cfg;
  obi_driver                driver;
  uvm_sequencer #(obi_item) sequencer;
  obi_monitor               mon;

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
    if (cfg.is_active == UVM_ACTIVE) begin
      if (cfg.mem == null) begin
        `uvm_fatal("CFG", "active obi_agent requires obi_agent_cfg.mem")
      end
      driver     = obi_driver::type_id::create("driver", this);
      driver.cfg = cfg;
      sequencer  = uvm_sequencer #(obi_item)::type_id::create("sequencer", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    if (cfg.is_active == UVM_ACTIVE) driver.seq_item_port.connect(sequencer.seq_item_export);
  endfunction

endclass
