// Runs one program (make sim UVM=core TEST=<test> SW=<program>) on the core, in lock-step with
// Spike, with zero-wait memories and no interrupts: the program must exit with code 0 and every
// instruction must match the reference. Derived tests change the traffic in configure().
//
// Plusargs: +HEX= and +SYM= (from sim.mk), +TIMEOUT=<cycles>, +SPIKE_TRACE=<file>.

class core_base_test extends uvm_test;

  core_env_cfg      cfg;
  core_env          env;
  core_traffic_vseq vseq;

  `uvm_component_utils(core_base_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    int unsigned n_words;
    super.build_phase(phase);
    cfg     = core_env_cfg::type_id::create("cfg");
    cfg.mem = mem_model::type_id::create("mem");
    cfg.mem.base = cfg.boot_addr;

    if (!$value$plusargs("HEX=%s", cfg.hex_path) || !$value$plusargs("SYM=%s", cfg.sym_path)) begin
      `uvm_fatal("CFG", "no +HEX= / +SYM=: run the test with make sim UVM=core SW=<program>")
    end
    void'($value$plusargs("TIMEOUT=%d", cfg.timeout));
    void'($value$plusargs("SPIKE_TRACE=%s", cfg.spike_trace));
    n_words = cfg.mem.load_hex(cfg.hex_path);
    cfg.load_sym(cfg.sym_path);
    cfg.tohost_addr  = cfg.symbol("tohost");
    cfg.has_irq_ack  = cfg.sym.exists("irq_ack");
    if (cfg.has_irq_ack) cfg.irq_ack_addr = cfg.sym["irq_ack"];
    `uvm_info("CFG", $sformatf("%s: %0d words at 0x%08h, tohost at 0x%08h", cfg.hex_path, n_words,
                               cfg.mem.base, cfg.tohost_addr), UVM_LOW)

    cfg.ibus_cfg     = ibus_agent_cfg::type_id::create("ibus_cfg");
    cfg.obi_cfg      = obi_agent_cfg::type_id::create("obi_cfg");
    cfg.irq_cfg      = irq_agent_cfg::type_id::create("irq_cfg");
    cfg.ibus_cfg.mem              = cfg.mem;
    cfg.obi_cfg.mem               = cfg.mem;
    cfg.obi_cfg.is_active         = UVM_ACTIVE;
    // Interrupt tests keep taking traps during the post-tohost drain, so trap_default may still
    // have a data access in flight when run_phase drops its objection.
    cfg.obi_cfg.check_idle_at_end = 1'b0;
    if (!uvm_config_db #(virtual ibus_if)::get(this, "", "ibus_vif", cfg.ibus_cfg.vif) ||
        !uvm_config_db #(virtual obi_if)::get(this, "", "obi_vif", cfg.obi_cfg.vif) ||
        !uvm_config_db #(virtual irq_if)::get(this, "", "irq_vif", cfg.irq_cfg.vif) ||
        !uvm_config_db #(virtual rvfi_if)::get(this, "", "rvfi_vif", cfg.rvfi_vif)) begin
      `uvm_fatal("CFG", "virtual interfaces not found in config_db")
    end

    vseq = core_traffic_vseq::type_id::create("vseq");
    configure();

    uvm_config_db #(core_env_cfg)::set(this, "env", "cfg", cfg);
    env = core_env::type_id::create("env", this);
  endfunction

  // Traffic and memory patches of a derived test: knobs of vseq, cfg and the agents' cfg. Runs
  // after the image is loaded and before Spike copies it.
  virtual function void configure();
  endfunction

  // Sets a word of the image the program reads (a flag in sw/common/crt0.S). The scoreboard copies
  // the memory into Spike afterwards, so both sides see the same value.
  function void patch_word(string symbol, bit [31:0] value);
    cfg.mem.write_word(cfg.symbol(symbol), value);
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    fork
      vseq.start(env.vseqr);
    join_none
    fork : wait_end
      cfg.tohost_ev.wait_trigger();
      begin
        repeat (cfg.timeout) @(posedge cfg.rvfi_vif.clk_i);
        `uvm_fatal("TIMEOUT", $sformatf("no tohost write after %0d cycles, %0d instructions retired",
                                        cfg.timeout, env.sb.n_retired))
      end
    join_any
    disable wait_end;
    // RVFI trails the commit by one instruction: let the last records reach the scoreboard.
    repeat (100) @(posedge cfg.rvfi_vif.clk_i);
    phase.drop_objection(this);
  endtask

  function void check_phase(uvm_phase phase);
    if (cfg.tohost_ev.is_on() && cfg.tohost_value != 32'd1) begin
      `uvm_error("TEST", $sformatf("the program exited with code %0d (tohost 0x%08h)",
                                   cfg.tohost_value >> 1, cfg.tohost_value))
    end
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
