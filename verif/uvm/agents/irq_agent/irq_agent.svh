// Interrupt agent: driver and sequencer. When an interrupt is taken, and with which lines, the
// RVFI agent reports (rvfi_intr, rvfi_ext_mip), so there is no monitor here.

class irq_agent extends uvm_agent;

  irq_agent_cfg             cfg;
  irq_driver                driver;
  uvm_sequencer #(irq_item) sequencer;

  `uvm_component_utils(irq_agent)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(irq_agent_cfg)::get(this, "", "cfg", cfg)) begin
      `uvm_fatal("CFG", "irq_agent_cfg not found in config_db")
    end
    driver     = irq_driver::type_id::create("driver", this);
    driver.cfg = cfg;
    sequencer  = uvm_sequencer #(irq_item)::type_id::create("sequencer", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    driver.seq_item_port.connect(sequencer.seq_item_export);
  endfunction

endclass
