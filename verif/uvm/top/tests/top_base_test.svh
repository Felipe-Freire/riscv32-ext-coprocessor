// Runs one program on soc_top (verif/uvm/top/README.md#running):
//   1. build: the environment, its interfaces, the program (+PROG=<build/sw/soc/name>,
//      +PROG_NAME=<name>, set by make sim UVM=top PROG=<name>);
//   2. run: the images of the program into the I-TCM, the D-TCM and the L2 through the backdoor,
//      with what the test adds (prepare(): parameters in .args, matrices), then the clocks
//      (clk_acc_i with a random period and phase per seed), the reset, and the wait for the end:
//      gpio_o[31], with the code in gpio_o[30:0] (rtl/top/README.md#test-protocol);
//   3. the code against the one the test expects (0 unless it says otherwise), then check_end().
// Plusargs: +MAX_CYCLES=<n> (default 20 M), +NO_COSIM, +ACC_PERIOD=<ns>, +EXPECT_CODE=<hex>.
class top_base_test extends uvm_test;

  top_env_cfg       cfg;
  top_env           env;
  virtual top_tb_if tb_vif;

  // The program the test needs, or "" for any; and what it ended with.
  string           required_prog;
  bit [30:0]       code;
  longint unsigned end_cycle;

  `uvm_component_utils(top_base_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    longint unsigned max_cycles;
    bit [31:0]       expect_code;
    super.build_phase(phase);
    cfg = top_env_cfg::type_id::create("cfg");
`ifdef GLS
    cfg.gls = 1'b1;
`endif
    if (!uvm_config_db #(virtual top_tb_if)::get(this, "", "tb_vif", tb_vif) ||
        !uvm_config_db #(virtual top_bd_if)::get(this, "", "bd_vif", cfg.bd_vif)) begin
      `uvm_fatal("CFG", "tb_vif or bd_vif missing from config_db")
    end
    cfg.tb_vif = tb_vif;
    if (!cfg.gls) get_internal_vifs();

    if (!$value$plusargs("PROG=%s", cfg.prog)) begin
      `uvm_fatal("PROG", "No program: run with make sim UVM=top TEST=<test> PROG=<program>")
    end
    if (!$value$plusargs("PROG_NAME=%s", cfg.prog_name)) cfg.prog_name = cfg.prog;
    if ($value$plusargs("MAX_CYCLES=%d", max_cycles)) cfg.max_cycles = max_cycles;
    if ($test$plusargs("NO_COSIM") || cfg.gls) cfg.has_cosim = 1'b0;

    configure();

    if ($value$plusargs("EXPECT_CODE=%h", expect_code)) cfg.expect_code = expect_code[30:0];
    if (required_prog != "" && cfg.prog_name != required_prog) begin
      `uvm_fatal("PROG", $sformatf("%s runs %s, not %s: run it with PROG=%s (or no PROG)",
                                   get_type_name(), required_prog, cfg.prog_name, required_prog))
    end
    uvm_config_db #(top_env_cfg)::set(this, "env", "cfg", cfg);
    env = top_env::type_id::create("env", this);
  endfunction

  function void get_internal_vifs();
    string periph_vif[soc_pkg::CTRL_NUM_SLV];
    cfg.core_obi_cfg = obi_agent_cfg::type_id::create("core_obi_cfg");
    cfg.dtcm_obi_cfg = obi_agent_cfg::type_id::create("dtcm_obi_cfg");
    cfg.core_axi_cfg = axi_agent_cfg::type_id::create("core_axi_cfg");
    cfg.dma_axi_cfg  = axi_agent_cfg::type_id::create("dma_axi_cfg");
    foreach (cfg.l2_axi_cfg[b]) cfg.l2_axi_cfg[b] = axi_agent_cfg::type_id::create("l2_axi_cfg");
    periph_vif[soc_pkg::CTRL_SLV_TIMER]  = "timer_vif";
    periph_vif[soc_pkg::CTRL_SLV_DMA]    = "dma_vif";
    periph_vif[soc_pkg::CTRL_SLV_COPROC] = "cop_vif";
    periph_vif[soc_pkg::CTRL_SLV_GPIO]   = "gpio_vif";
    foreach (cfg.periph_cfg[p]) begin
      cfg.periph_cfg[p]           = axil_agent_cfg::type_id::create(periph_vif[p]);
      cfg.periph_cfg[p].is_active = UVM_PASSIVE;
      if (!uvm_config_db #(virtual axil_if)::get(this, "", periph_vif[p], cfg.periph_cfg[p].vif)) begin
        `uvm_fatal("CFG", {periph_vif[p], " missing from config_db"})
      end
    end
    cfg.cop_cfg          = coproc_env_cfg::type_id::create("cop_cfg");
    cfg.cop_cfg.axil_cfg = cfg.periph_cfg[soc_pkg::CTRL_SLV_COPROC];
    cfg.cop_cfg.a_cfg    = axis_agent_cfg::type_id::create("a_cfg");
    cfg.cop_cfg.b_cfg    = axis_agent_cfg::type_id::create("b_cfg");
    cfg.cop_cfg.c_cfg    = axis_agent_cfg::type_id::create("c_cfg");
    cfg.cop_cfg.a_cfg.is_active  = UVM_PASSIVE;
    cfg.cop_cfg.b_cfg.is_active  = UVM_PASSIVE;
    cfg.cop_cfg.c_cfg.is_active  = UVM_PASSIVE;
    cfg.cop_cfg.a_cfg.data_width = dma_pkg::AB_STREAM_W;
    cfg.cop_cfg.b_cfg.data_width = dma_pkg::AB_STREAM_W;
    cfg.cop_cfg.c_cfg.data_width = dma_pkg::C_STREAM_W;
    cfg.cop_cfg.min_jobs         = 0;
    if (!uvm_config_db #(virtual top_fetch_if)::get(this, "", "fetch_vif", cfg.fetch_vif) ||
        !uvm_config_db #(virtual top_irq_if)::get(this, "", "irq_vif", cfg.irq_vif) ||
        !uvm_config_db #(virtual top_retire_if)::get(this, "", "retire_vif", cfg.retire_vif) ||
        !uvm_config_db #(virtual coproc_tb_if)::get(this, "", "cop_tb_vif", cfg.cop_cfg.tb_vif) ||
        !uvm_config_db #(virtual obi_if)::get(this, "", "core_obi_vif", cfg.core_obi_cfg.vif) ||
        !uvm_config_db #(virtual obi_if)::get(this, "", "dtcm_obi_vif", cfg.dtcm_obi_cfg.vif) ||
        !uvm_config_db #(virtual axi_if)::get(this, "", "core_axi_vif", cfg.core_axi_cfg.vif) ||
        !uvm_config_db #(virtual axi_if)::get(this, "", "dma_axi_vif", cfg.dma_axi_cfg.vif) ||
        !uvm_config_db #(virtual axi_if)::get(this, "", "l2_axi0_vif", cfg.l2_axi_cfg[0].vif) ||
        !uvm_config_db #(virtual axi_if)::get(this, "", "l2_axi1_vif", cfg.l2_axi_cfg[1].vif) ||
        !uvm_config_db #(virtual axis_if)::get(this, "", "a_vif", cfg.cop_cfg.a_cfg.vif) ||
        !uvm_config_db #(virtual axis_if)::get(this, "", "b_vif", cfg.cop_cfg.b_cfg.vif) ||
        !uvm_config_db #(virtual axis_if)::get(this, "", "c_vif", cfg.cop_cfg.c_cfg.vif)) begin
      `uvm_fatal("CFG", "A virtual interface is missing from config_db")
    end
  endfunction

  // Tests set required_prog, cfg and the clocks here, before anything is built from them.
  virtual function void configure();
  endfunction

  // Tests add to the images here (cfg.itcm, cfg.dtcm, cfg.l2) before they go into the DUT.
  virtual function void prepare();
  endfunction

  // Tests check the results here, after the end of the run. At gate level only the backdoor and the
  // pins are there: a check that needs a monitor of the environment is skipped (cfg.gls).
  virtual function void check_end();
  endfunction

  function void start_of_simulation_phase(uvm_phase phase);
    real acc;
    if ($value$plusargs("ACC_PERIOD=%f", acc)) tb_vif.acc_period = acc * 1ns;
    else tb_vif.acc_period = $urandom_range(25, 400) * 0.1ns;
    tb_vif.acc_phase = $urandom_range(0, 99) * 0.01 * tb_vif.acc_period;
    `uvm_info("TEST", $sformatf("program %s; clk_i %0.2f ns, clk_acc_i %0.2f ns, phase %0.2f ns; %s",
                                cfg.prog_name, tb_vif.sys_period, tb_vif.acc_period,
                                tb_vif.acc_phase,
                                cfg.gls ? "gate level" : (cfg.has_cosim ? "Spike in lock-step"
                                                                         : "no co-simulation")),
              UVM_LOW)
    // UVM Log
    uvm_top.print_topology();
  endfunction

  // ---- Images -----------------------------------------------------------------------------------

  function void load_images();
    cfg.itcm = top_image::type_id::create("itcm");
    cfg.dtcm = top_image::type_id::create("dtcm");
    cfg.l2   = top_image::type_id::create("l2");
    cfg.itcm.init(soc_pkg::ITCM_BASE, soc_pkg::ITCM_SIZE);
    cfg.dtcm.init(soc_pkg::DTCM_BASE, soc_pkg::DTCM_SIZE);
    cfg.l2.init(soc_pkg::L2_BASE, soc_pkg::L2_SIZE);
    if (cfg.itcm.load_hex({cfg.prog, ".itcm.hex"}) == 0) begin
      `uvm_fatal("PROG", $sformatf("%s.itcm.hex: no code", cfg.prog))
    end
    void'(cfg.dtcm.load_hex({cfg.prog, ".dtcm.hex"}));
    void'(cfg.l2.load_hex({cfg.prog, ".l2.hex"}));
    // The rest of the I-TCM is 0 (an illegal instruction): the core may fetch past the program.
    for (int unsigned i = 0; i < cfg.itcm.words; i++) begin
      if (!cfg.itcm.mem.exists(i)) cfg.itcm.mem[i] = 32'h0;
    end
  endfunction

  function void write_images();
    bit [127:0] rows[int unsigned];
    foreach (cfg.itcm.mem[i]) cfg.bd_vif.itcm_write(i, cfg.itcm.mem[i]);
    foreach (cfg.dtcm.mem[i]) cfg.bd_vif.dtcm_write(i, cfg.dtcm.mem[i]);
    foreach (cfg.l2.mem[i]) begin
      int unsigned r = i / 4;
      if (!rows.exists(r)) rows[r] = '0;
      rows[r][32 * (i % 4) +: 32] = cfg.l2.mem[i];
    end
    foreach (rows[r]) begin
      cfg.bd_vif.l2_write(16 * r / soc_pkg::L2_BANK_SIZE, (16 * r % soc_pkg::L2_BANK_SIZE) / 16,
                          rows[r]);
    end
  endfunction

  // SOC_ARGS (sw/common/soc.h) at the start of the D-TCM.
  function void write_args(int unsigned m, int unsigned n, int unsigned k, int unsigned mode,
                           int unsigned seed, int unsigned arg0 = 0, int unsigned arg1 = 0);
    bit [31:0] a = soc_pkg::DTCM_BASE;
    cfg.dtcm.write_word(a + 'h00, 32'h5052_4F47);
    cfg.dtcm.write_word(a + 'h04, m);
    cfg.dtcm.write_word(a + 'h08, n);
    cfg.dtcm.write_word(a + 'h0C, k);
    cfg.dtcm.write_word(a + 'h10, mode);
    cfg.dtcm.write_word(a + 'h14, seed);
    for (int i = 0; i < 6; i++) cfg.dtcm.write_word(a + 'h18 + 4 * i, i == 0 ? arg0 : i == 1 ? arg1 : 0);
    for (int i = 0; i < 4; i++) cfg.dtcm.write_word(a + 'h30 + 4 * i, 32'h0);
  endfunction

  // SOC_ARGS result[i], left by the program.
  function bit [31:0] read_result(int unsigned i);
    return cfg.bd_vif.dtcm_read(('h30 >> 2) + i);
  endfunction

  function bit [31:0] l2_read_word(bit [31:0] addr);
    bit [31:0]  off = addr - soc_pkg::L2_BASE;
    bit [127:0] row = cfg.bd_vif.l2_read(off / soc_pkg::L2_BANK_SIZE,
                                         (off % soc_pkg::L2_BANK_SIZE) / 16);
    return row[32 * off[3:2] +: 32];
  endfunction

  // ---- Run --------------------------------------------------------------------------------------

  // Optional concurrent external pin stimulus (overridden by tests driving gpio_i or mid-run reset).
  virtual task run_stimulus();
    @(posedge tb_vif.clk);
    wait (1'b0);
  endtask

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    load_images();
    prepare();
    write_images();
    env.images_loaded();
    tb_vif.clocks_on = 1'b1;
    tb_vif.reset(10);
    fork
      wait_end();
      run_stimulus();
    join_any
    disable fork;
    repeat (20) @(posedge tb_vif.clk);
    phase.drop_objection(this);
  endtask

  task wait_end();
    forever begin
      @(tb_vif.cb);
      if (tb_vif.cb.gpio_o[31] === 1'b1) break;
      if (tb_vif.cycles >= cfg.max_cycles) begin
        `uvm_fatal("TEST", $sformatf("%s did not end in %0d cycles (gpio_o 0x%08h)", cfg.prog_name,
                                     cfg.max_cycles, tb_vif.cb.gpio_o))
      end
    end
    code      = tb_vif.cb.gpio_o[30:0];
    end_cycle = tb_vif.cycles;
    if (code !== cfg.expect_code) begin
      `uvm_error("TEST", $sformatf("%s ended with code 0x%08h, expected 0x%08h%s", cfg.prog_name,
                                   code, cfg.expect_code,
                                   code[30:16] == 15'h0BAD ? " (a trap nobody handled)" : ""))
    end else begin
      `uvm_info("TEST", $sformatf("%s ended with code 0x%0h after %0d cycles", cfg.prog_name, code,
                                  end_cycle), UVM_LOW)
    end
  endtask

  function void check_phase(uvm_phase phase);
    check_end();
    if (!cfg.gls && cfg.has_coverage) sample_sys();
  endfunction

  function void report_phase(uvm_phase phase);
    uvm_report_server srv = uvm_report_server::get_server();
    if (srv.get_severity_count(UVM_ERROR) + srv.get_severity_count(UVM_FATAL) == 0) begin
      `uvm_info("TEST", "TEST PASSED", UVM_NONE)
    end else begin
      `uvm_info("TEST", "TEST FAILED", UVM_NONE)
    end
  endfunction

  // cg_sys: what this run exercised (overridden by tests with specialized flags).
  virtual function void sample_sys();
    real ratio = (tb_vif.sys_period > 0) ? (tb_vif.acc_period / tb_vif.sys_period) : 1.0;
    bit  has_ov = (env.dma_scb != null) && (env.dma_scb.overlap_same + env.dma_scb.overlap_diff > 0);
    env.cov.sample(cfg.prog_name,
                   env.irq_mon.taken_external != 0,
                   env.irq_mon.taken_timer != 0 && cfg.prog_name == "soc_watchdog",
                   has_ov,
                   env.cop_scb.jobs,
                   (env.dma_scb != null) && (env.dma_scb.dma_decerrs > 0),
                   (env.cosim != null) && (env.cosim.resets > 0),
                   tb_vif.gpio_drive,
                   1'b0,
                   env.irq_mon.both_pending_taken > 0,
                   ratio);
  endfunction

endclass
