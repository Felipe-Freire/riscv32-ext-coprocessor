// UVM environment of dma_top: AXI4-Lite master + BUSY-aware RAL, active AXI4 128-bit subordinate
// memory model, A/B 64-bit stream slaves, C 128-bit stream master, scoreboard and coverage.
class dma_env extends uvm_env;

  dma_env_cfg       cfg;
  axil_agent        axil_agt;
  axi_agent         axi_agt;
  axis_agent        a_agt;
  axis_agent        b_agt;
  axis_agent        c_agt;
  dma_reg_block     regmodel;
  axil_reg_adapter  adapter;
  dma_reg_predictor predictor;
  dma_scoreboard    scb;
  dma_coverage      cov;
  dma_vseqr         vseqr;

  `uvm_component_utils(dma_env)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(dma_env_cfg)::get(this, "", "cfg", cfg)) begin
      `uvm_fatal("CFG", "dma_env_cfg not found in config_db")
    end

    uvm_config_db #(axil_agent_cfg)::set(this, "axil_agt", "cfg", cfg.axil_cfg);
    uvm_config_db #(axi_agent_cfg)::set(this, "axi_agt", "cfg", cfg.axi_cfg);
    uvm_config_db #(axis_agent_cfg)::set(this, "a_agt", "cfg", cfg.a_cfg);
    uvm_config_db #(axis_agent_cfg)::set(this, "b_agt", "cfg", cfg.b_cfg);
    uvm_config_db #(axis_agent_cfg)::set(this, "c_agt", "cfg", cfg.c_cfg);

    axil_agt = axil_agent::type_id::create("axil_agt", this);
    axi_agt  = axi_agent::type_id::create("axi_agt", this);
    a_agt    = axis_agent::type_id::create("a_agt", this);
    b_agt    = axis_agent::type_id::create("b_agt", this);
    c_agt    = axis_agent::type_id::create("c_agt", this);

    regmodel = dma_reg_block::type_id::create("regmodel");
    regmodel.build();
    adapter       = axil_reg_adapter::type_id::create("adapter");
    predictor     = dma_reg_predictor::type_id::create("predictor", this);
    predictor.cfg = cfg;

    if (cfg.has_coverage) begin
      cov     = dma_coverage::type_id::create("cov", this);
      cov.cfg = cfg;
    end

    scb     = dma_scoreboard::type_id::create("scb", this);
    scb.cfg = cfg;
    scb.cov = cov;

    vseqr = dma_vseqr::type_id::create("vseqr", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    regmodel.default_map.set_sequencer(axil_agt.sqr, adapter);
    regmodel.default_map.set_auto_predict(0);
    predictor.map     = regmodel.default_map;
    predictor.adapter = adapter;
    axil_agt.mon.ap.connect(predictor.bus_in);

    axil_agt.mon.ap.connect(scb.axil_export);
    axi_agt.mon.ap.connect(scb.axi_export);
    a_agt.mon.ap.connect(scb.a_export);
    b_agt.mon.ap.connect(scb.b_export);
    c_agt.mon.ap.connect(scb.c_export);

    vseqr.cfg      = cfg;
    vseqr.axil_sqr = axil_agt.sqr;
    vseqr.c_sqr    = c_agt.sqr;
    vseqr.axi_slv  = axi_agt.slv;
    vseqr.regmodel = regmodel;
    vseqr.scb      = scb;
    vseqr.cov      = cov;
  endfunction

endclass
