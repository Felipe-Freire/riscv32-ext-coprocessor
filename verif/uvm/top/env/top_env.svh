// Environment of soc_top (verif/uvm/top/README.md). Every bus agent is passive: the core runs the
// program, and the environment watches the internal ports and checks the data flow:
//
//   core_obi -> route_scb <- dtcm_obi, core_axi, periph[*]   routing of every core access
//   core_obi -> obi_cov                                      OBI latency, BE, L2 lanes (cg_obi)
//   dma_axi, l2_axi[*], periph[DMA], core_axi -> dma_scb     DMA->L2/DECERR routing & cg_dma
//   dtcm_obi, l2_axi[*] -> mem_scb                           D-TCM and L2 against their shadow
//   fetch_mon                                                instructions against ROM and image
//   periph[COPROC], a, b, c -> cop_scb (verif/uvm/coproc)    the coprocessor against its model
//   periph[TIMER, DMA, GPIO] -> predictor -> regmodel        register reads against the mirror
//   periph[GPIO] + tb_vif pins -> gpio_mon                   pin checks & cg_gpio
//   retire -> cosim                                          the core against Spike, lock-step
//   irq_mon, route_scb.cg_bus, dma_scb.cg_dma_*, obi_cov,
//   gpio_mon, cov.cg_sys, cop_cov                            functional coverage
// At gate level only the pins remain, and the test checks the end of the run alone.
class top_env extends uvm_env;

  top_env_cfg cfg;

  obi_agent  core_obi_agt, dtcm_obi_agt;
  axi_agent  core_axi_agt, dma_axi_agt, l2_axi_agt[soc_pkg::DATA_NUM_SLV];
  axil_agent periph_agt[soc_pkg::CTRL_NUM_SLV];
  axis_agent a_agt, b_agt, c_agt;

  top_fetch_monitor    fetch_mon;
  top_irq_monitor      irq_mon;
  top_mem_scoreboard   mem_scb;
  top_route_scoreboard route_scb;
  top_dma_scoreboard   dma_scb;
  top_obi_coverage     obi_cov;
  top_gpio_monitor     gpio_mon;
  top_periph_tap       periph_tap[soc_pkg::CTRL_NUM_SLV];
  coproc_scoreboard    cop_scb;
  coproc_coverage      cop_cov;
  top_reg_block        regmodel;
  axil_reg_adapter     adapter;
  top_reg_predictor    predictor;
  top_cosim            cosim;
  top_coverage         cov;

  `uvm_component_utils(top_env)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(top_env_cfg)::get(this, "", "cfg", cfg)) begin
      `uvm_fatal("CFG", "top_env_cfg not found in config_db")
    end
    cov = top_coverage::type_id::create("cov", this);
    if (cfg.gls) return;

    uvm_config_db #(obi_agent_cfg)::set(this, "core_obi_agt", "cfg", cfg.core_obi_cfg);
    uvm_config_db #(obi_agent_cfg)::set(this, "dtcm_obi_agt", "cfg", cfg.dtcm_obi_cfg);
    uvm_config_db #(axi_agent_cfg)::set(this, "core_axi_agt", "cfg", cfg.core_axi_cfg);
    uvm_config_db #(axi_agent_cfg)::set(this, "dma_axi_agt", "cfg", cfg.dma_axi_cfg);
    core_obi_agt = obi_agent::type_id::create("core_obi_agt", this);
    dtcm_obi_agt = obi_agent::type_id::create("dtcm_obi_agt", this);
    core_axi_agt = axi_agent::type_id::create("core_axi_agt", this);
    dma_axi_agt  = axi_agent::type_id::create("dma_axi_agt", this);
    foreach (l2_axi_agt[b]) begin
      string n = $sformatf("l2_axi_agt%0d", b);
      uvm_config_db #(axi_agent_cfg)::set(this, n, "cfg", cfg.l2_axi_cfg[b]);
      l2_axi_agt[b] = axi_agent::type_id::create(n, this);
    end
    foreach (periph_agt[p]) begin
      string n = $sformatf("periph_agt%0d", p);
      uvm_config_db #(axil_agent_cfg)::set(this, n, "cfg", cfg.periph_cfg[p]);
      periph_agt[p] = axil_agent::type_id::create(n, this);
      periph_tap[p] = top_periph_tap::type_id::create($sformatf("periph_tap%0d", p), this);
      periph_tap[p].idx = p;
    end
    uvm_config_db #(axis_agent_cfg)::set(this, "a_agt", "cfg", cfg.cop_cfg.a_cfg);
    uvm_config_db #(axis_agent_cfg)::set(this, "b_agt", "cfg", cfg.cop_cfg.b_cfg);
    uvm_config_db #(axis_agent_cfg)::set(this, "c_agt", "cfg", cfg.cop_cfg.c_cfg);
    a_agt = axis_agent::type_id::create("a_agt", this);
    b_agt = axis_agent::type_id::create("b_agt", this);
    c_agt = axis_agent::type_id::create("c_agt", this);

    fetch_mon     = top_fetch_monitor::type_id::create("fetch_mon", this);
    fetch_mon.cfg = cfg;
    irq_mon       = top_irq_monitor::type_id::create("irq_mon", this);
    irq_mon.cfg   = cfg;
    mem_scb       = top_mem_scoreboard::type_id::create("mem_scb", this);
    mem_scb.cfg   = cfg;
    route_scb     = top_route_scoreboard::type_id::create("route_scb", this);
    route_scb.cfg = cfg;
    dma_scb       = top_dma_scoreboard::type_id::create("dma_scb", this);
    dma_scb.cfg   = cfg;
    obi_cov       = top_obi_coverage::type_id::create("obi_cov", this);
    obi_cov.cfg   = cfg;
    gpio_mon      = top_gpio_monitor::type_id::create("gpio_mon", this);
    gpio_mon.cfg  = cfg;
    cop_scb       = coproc_scoreboard::type_id::create("cop_scb", this);
    cop_scb.cfg   = cfg.cop_cfg;
    if (cfg.has_coverage) cop_cov = coproc_coverage::type_id::create("cop_cov", this);

    regmodel = top_reg_block::type_id::create("regmodel");
    regmodel.build();
    regmodel.reset();
    adapter       = axil_reg_adapter::type_id::create("adapter");
    predictor     = top_reg_predictor::type_id::create("predictor", this);
    predictor.cfg = cfg;

    if (cfg.has_cosim) begin
      cosim     = top_cosim::type_id::create("cosim", this);
      cosim.cfg = cfg;
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    if (cfg.gls) return;
    core_obi_agt.mon.ap.connect(route_scb.core_export);
    core_obi_agt.mon.ap.connect(obi_cov.analysis_export);
    dtcm_obi_agt.mon.ap.connect(route_scb.dtcm_export);
    dtcm_obi_agt.mon.ap.connect(mem_scb.dtcm_export);
    core_axi_agt.mon.ap.connect(route_scb.axi_export);
    core_axi_agt.mon.ap.connect(dma_scb.core_axi_export);
    dma_axi_agt.mon.ap.connect(dma_scb.dma_axi_export);
    l2_axi_agt[0].mon.ap.connect(dma_scb.l2_0_export);
    l2_axi_agt[1].mon.ap.connect(dma_scb.l2_1_export);
    foreach (l2_axi_agt[b]) l2_axi_agt[b].mon.ap.connect(mem_scb.l2_export);
    foreach (periph_agt[p]) begin
      periph_tap[p].scb = route_scb;
      periph_agt[p].mon.ap.connect(periph_tap[p].analysis_export);
    end

    periph_agt[soc_pkg::CTRL_SLV_DMA].mon.ap.connect(dma_scb.dma_reg_export);
    periph_agt[soc_pkg::CTRL_SLV_GPIO].mon.ap.connect(gpio_mon.analysis_export);

    periph_agt[soc_pkg::CTRL_SLV_COPROC].mon.ap.connect(cop_scb.reg_export);
    a_agt.mon.ap.connect(cop_scb.a_export);
    b_agt.mon.ap.connect(cop_scb.b_export);
    c_agt.mon.ap.connect(cop_scb.c_export);
    if (cfg.has_coverage) cop_scb.job_ap.connect(cop_cov.analysis_export);

    predictor.map     = regmodel.default_map;
    predictor.adapter = adapter;
    periph_agt[soc_pkg::CTRL_SLV_TIMER].mon.ap.connect(predictor.bus_in);
    periph_agt[soc_pkg::CTRL_SLV_DMA].mon.ap.connect(predictor.bus_in);
    periph_agt[soc_pkg::CTRL_SLV_GPIO].mon.ap.connect(predictor.bus_in);
  endfunction

  // Keep RAL mirror synchronized across mid-operation resets.
  task run_phase(uvm_phase phase);
    if (cfg.gls) return;
    forever begin
      @(negedge cfg.tb_vif.rst_n);
      regmodel.reset();
    end
  endtask

  // End-of-test quiescent check (verification plan 2.2.1): coprocessor FIFOs empty and DMA idle.
  function void check_phase(uvm_phase phase);
    if (cfg.gls) return;
    if (!cfg.tb_vif.cop_a_empty || !cfg.tb_vif.cop_b_empty || !cfg.tb_vif.cop_c_empty) begin
      `uvm_error("TOP_ENV", $sformatf("Coprocessor FIFOs not empty at end (empty A=%b B=%b C=%b)",
                                      cfg.tb_vif.cop_a_empty, cfg.tb_vif.cop_b_empty,
                                      cfg.tb_vif.cop_c_empty))
    end
    if (cfg.tb_vif.cop_busy) begin
      `uvm_error("TOP_ENV", "Coprocessor still BUSY at end of test")
    end
    if (cfg.tb_vif.dma_busy != 3'b000) begin
      `uvm_error("TOP_ENV", $sformatf("DMA channels still BUSY at end of test (busy=%3b)",
                                      cfg.tb_vif.dma_busy))
    end
  endfunction

  // The test has loaded the images into the DUT: the shadows and Spike start from them.
  function void images_loaded();
    if (cfg.gls) return;
    mem_scb.images_loaded();
    if (cosim != null) cosim.images_loaded();
  endfunction

endclass
