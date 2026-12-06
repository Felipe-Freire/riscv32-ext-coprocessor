// Base UVM test for dma_top: builds dma_env, starts the clock, resets the DUT and runs main().
// Plusargs:
//   +JOBS=<n>       number of iterations for randomized tests (dma_rand_test, dma_reset_test)
//   +RAND_ZERO=1    include random zero-length/zero-count descriptors inside dma_rand_test
//   +UVM_TIMEOUT=.. overrides the 100 ms default simulation timeout
class dma_base_test extends uvm_test;

  dma_env_cfg       cfg;
  dma_env           env;
  virtual dma_tb_if tb_vif;

  `uvm_component_utils(dma_base_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_top.set_timeout(100ms, 1);

    cfg          = dma_env_cfg::type_id::create("cfg");
    cfg.axil_cfg = axil_agent_cfg::type_id::create("axil_cfg");
    cfg.axi_cfg  = axi_agent_cfg::type_id::create("axi_cfg");
    cfg.a_cfg    = axis_agent_cfg::type_id::create("a_cfg");
    cfg.b_cfg    = axis_agent_cfg::type_id::create("b_cfg");
    cfg.c_cfg    = axis_agent_cfg::type_id::create("c_cfg");

`ifdef GLS
    cfg.gls          = 1'b1;
    cfg.has_coverage = 1'b0;
`endif

    cfg.axil_cfg.is_active = UVM_ACTIVE;
    cfg.axil_cfg.delays    = 1'b1;

    cfg.axi_cfg.is_active          = UVM_ACTIVE;
    cfg.axi_cfg.check_range        = 1'b1;
    cfg.axi_cfg.mem_base           = cfg.mem_base;
    cfg.axi_cfg.mem_size           = cfg.mem_size;
    cfg.axi_cfg.max_outstanding_rd = 4;
    cfg.axi_cfg.max_outstanding_wr = 4;

    cfg.a_cfg.is_active  = UVM_ACTIVE;
    cfg.a_cfg.mode       = AxisSlave;
    cfg.a_cfg.data_width = dma_pkg::AB_STREAM_W;

    cfg.b_cfg.is_active  = UVM_ACTIVE;
    cfg.b_cfg.mode       = AxisSlave;
    cfg.b_cfg.data_width = dma_pkg::AB_STREAM_W;

    cfg.c_cfg.is_active  = UVM_ACTIVE;
    cfg.c_cfg.mode       = AxisMaster;
    cfg.c_cfg.data_width = dma_pkg::C_STREAM_W;

    if (!uvm_config_db #(virtual dma_tb_if)::get(this, "", "tb_vif", tb_vif) ||
        !uvm_config_db #(virtual axil_if)::get(this, "", "axil_vif", cfg.axil_cfg.vif) ||
        !uvm_config_db #(virtual axi_if)::get(this, "", "axi_vif", cfg.axi_cfg.vif) ||
        !uvm_config_db #(virtual axis_if)::get(this, "", "a_vif", cfg.a_cfg.vif) ||
        !uvm_config_db #(virtual axis_if)::get(this, "", "b_vif", cfg.b_cfg.vif) ||
        !uvm_config_db #(virtual axis_if)::get(this, "", "c_vif", cfg.c_cfg.vif)) begin
      `uvm_fatal("CFG", "A virtual interface is missing from config_db")
    end
    cfg.tb_vif = tb_vif;

    configure();
    uvm_config_db #(dma_env_cfg)::set(this, "env", "cfg", cfg);
    env = dma_env::type_id::create("env", this);
  endfunction

  virtual function void configure();
  endfunction

  function void start_of_simulation_phase(uvm_phase phase);
    `uvm_info("TEST", $sformatf("clk_i %0.2f ns, gls=%0b", tb_vif.sys_period, cfg.gls), UVM_LOW)
    tb_vif.clocks_on = 1'b1;
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    tb_vif.pulse_reset(10, 0ns);
    tb_vif.wait_cycles(2);
    main();
    tb_vif.wait_cycles(10);
    phase.drop_objection(this);
  endtask

  virtual task main();
  endtask

  function int unsigned plusarg_jobs(int unsigned dflt);
    int unsigned n;
    return $value$plusargs("JOBS=%d", n) ? n : dflt;
  endfunction

  function void report_phase(uvm_phase phase);
    uvm_report_server srv = uvm_report_server::get_server();
    if (srv.get_severity_count(UVM_ERROR) + srv.get_severity_count(UVM_FATAL) == 0) begin
      `uvm_info("TEST", "TEST PASSED", UVM_NONE)
    end else begin
      `uvm_info("TEST", "TEST FAILED", UVM_NONE)
    end
  endfunction

endclass
