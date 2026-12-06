// RVFI agent: passive, a monitor only.

class rvfi_agent extends uvm_agent;

  virtual rvfi_if vif;
  rvfi_monitor    monitor;

  `uvm_component_utils(rvfi_agent)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(virtual rvfi_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("CFG", "virtual rvfi_if not found in config_db")
    end
    monitor     = rvfi_monitor::type_id::create("monitor", this);
    monitor.vif = vif;
  endfunction

endclass
