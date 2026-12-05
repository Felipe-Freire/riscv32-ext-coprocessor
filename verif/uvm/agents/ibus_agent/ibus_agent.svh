// Instruction port agent: a responder only. What the core really executed is reported by the RVFI
// agent, so there is no monitor here.

class ibus_agent extends uvm_agent;

  ibus_agent_cfg cfg;
  ibus_driver    driver;

  `uvm_component_utils(ibus_agent)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(ibus_agent_cfg)::get(this, "", "cfg", cfg)) begin
      `uvm_fatal("CFG", "ibus_agent_cfg not found in config_db")
    end
    driver     = ibus_driver::type_id::create("driver", this);
    driver.cfg = cfg;
  endfunction

endclass
