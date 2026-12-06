// Core environment: responders on both memory ports, the interrupt lines, the RVFI monitor feeding
// the Spike scoreboard and the coverage, and the monitor of the program's own stores.
//
//   ibus_agent ──> rv32_core <──> obi_agent ──> core_sw_monitor (tohost, irq_ack ──> irq_agent)
//                     │    ^                └──> core_coverage
//                     │    └── irq_agent
//                     └──> rvfi_agent ──> core_scoreboard (Spike, lock-step)
//                                     └──> core_coverage

class core_env extends uvm_env;

  core_env_cfg    cfg;

  ibus_agent      ibus;
  obi_agent       obi;
  irq_agent       irq;
  rvfi_agent      rvfi;

  core_sw_monitor sw_mon;
  core_scoreboard sb;
  core_coverage   cov;
  core_vseqr      vseqr;

  `uvm_component_utils(core_env)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(core_env_cfg)::get(this, "", "cfg", cfg)) begin
      `uvm_fatal("CFG", "core_env_cfg not found in config_db")
    end
    uvm_config_db #(ibus_agent_cfg)::set(this, "ibus", "cfg", cfg.ibus_cfg);
    uvm_config_db #(obi_agent_cfg)::set(this, "obi", "cfg", cfg.obi_cfg);
    uvm_config_db #(irq_agent_cfg)::set(this, "irq", "cfg", cfg.irq_cfg);
    uvm_config_db #(virtual rvfi_if)::set(this, "rvfi", "vif", cfg.rvfi_vif);

    ibus   = ibus_agent::type_id::create("ibus", this);
    obi    = obi_agent::type_id::create("obi", this);
    irq    = irq_agent::type_id::create("irq", this);
    rvfi   = rvfi_agent::type_id::create("rvfi", this);
    sw_mon = core_sw_monitor::type_id::create("sw_mon", this);
    sb     = core_scoreboard::type_id::create("sb", this);
    cov    = core_coverage::type_id::create("cov", this);
    vseqr  = core_vseqr::type_id::create("vseqr", this);
    sw_mon.cfg = cfg;
    sb.cfg     = cfg;
  endfunction

  function void connect_phase(uvm_phase phase);
    rvfi.monitor.ap.connect(sb.analysis_export);
    rvfi.monitor.ap.connect(cov.rvfi_imp);
    obi.monitor.ap.connect(sw_mon.analysis_export);
    obi.monitor.ap.connect(cov.obi_imp);
    sw_mon.irq_drv = irq.driver;
    vseqr.obi_sqr  = obi.sequencer;
    vseqr.irq_sqr  = irq.sequencer;
  endfunction

endclass
