// The interrupts of soc_top at the core (top_irq_if, which also asserts that each one is taken, in
// time, with external priority over timer, and only for a line that was high): counts them for the
// tests and covers how they came.
//   cg_irq  which line, both pending at once, cycles from pending to taken, held back by a load or
//           store in flight (rv32_csr irq_allowed_i), a line raised while masked (per source), and
//           MRET immediately re-entering the handler for another pending interrupt (CORE-22).
class top_irq_monitor extends uvm_monitor;

  top_env_cfg  cfg;
  int unsigned taken_timer, taken_external, rises_timer, rises_external;
  int unsigned both_pending_taken, mret_reenters;

  bit          take_ext, both, blocked_seen, masked_rise;
  bit          masked_timer, masked_ext, mret_reenter;
  int unsigned latency;

  covergroup cg_irq;
    option.per_instance = 1;
    cp_kind:         coverpoint take_ext { bins timer = {0}; bins external = {1}; }
    cp_both:         coverpoint both;
    cp_latency:      coverpoint latency { bins now = {[0:1]}; bins short_ = {[2:4]}; bins long_ = {[5:$]}; }
    cp_blocked:      coverpoint blocked_seen;
    cp_masked:       coverpoint masked_rise;
    cp_mret_reenter: coverpoint mret_reenter;
    x_kind_blocked:  cross cp_kind, cp_blocked;
    x_kind_latency:  cross cp_kind, cp_latency;
    x_kind_masked:   cross cp_kind, cp_masked;
  endgroup

  `uvm_component_utils(top_irq_monitor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_irq = new();
    cg_irq.set_inst_name({get_full_name(), ".cg_irq"});
  endfunction

  task run_phase(uvm_phase phase);
    virtual top_irq_if vif = cfg.irq_vif;
    bit prev_timer = 0, prev_ext = 0, pending;
    int unsigned wait_cycles = 0;
    int unsigned since_mret  = 100;
    forever begin
      @(vif.cb);
      if (vif.cb.rst_ni !== 1'b1) begin
        prev_timer   = 0;
        prev_ext     = 0;
        wait_cycles  = 0;
        since_mret   = 100;
        blocked_seen = 1'b0;
        masked_timer = 1'b0;
        masked_ext   = 1'b0;
        continue;
      end
      if (vif.cb.mret_take) since_mret = 0;
      else if (since_mret < 100) since_mret++;

      if (vif.cb.irq_timer && !prev_timer) begin
        rises_timer++;
        if (!(vif.cb.mie && vif.cb.mtie)) masked_timer = 1'b1;
      end
      if (vif.cb.irq_external && !prev_ext) begin
        rises_external++;
        if (!(vif.cb.mie && vif.cb.meie)) masked_ext = 1'b1;
      end
      prev_timer = vif.cb.irq_timer;
      prev_ext   = vif.cb.irq_external;

      pending = vif.cb.mie && ((vif.cb.mtie && vif.cb.irq_timer) ||
                               (vif.cb.meie && vif.cb.irq_external));
      if (vif.cb.irq_take) begin
        take_ext     = vif.cb.take_external;
        both         = vif.cb.mtie && vif.cb.irq_timer && vif.cb.meie && vif.cb.irq_external;
        latency      = wait_cycles;
        masked_rise  = take_ext ? masked_ext : masked_timer;
        mret_reenter = (since_mret <= 8);
        if (both)         both_pending_taken++;
        if (mret_reenter) mret_reenters++;
        if (take_ext) begin
          taken_external++;
          masked_ext = 1'b0;
        end else begin
          taken_timer++;
          masked_timer = 1'b0;
        end
        if (cfg.has_coverage) cg_irq.sample();
        wait_cycles  = 0;
        blocked_seen = 1'b0;
      end else if (pending) begin
        wait_cycles++;
        if (vif.cb.blocked) blocked_seen = 1'b1;
      end else begin
        wait_cycles  = 0;
        blocked_seen = 1'b0;
      end
    end
  endtask

  function void report_phase(uvm_phase phase);
    `uvm_info("IRQ", $sformatf({"interrupts taken: timer %0d, external %0d (lines raised %0d, %0d; ",
                                "both pending %0d; MRET re-entries %0d)"},
                               taken_timer, taken_external, rises_timer, rises_external,
                               both_pending_taken, mret_reenters), UVM_LOW)
    if (cfg.has_coverage) begin
      `uvm_info("COV", $sformatf("cg_irq %.1f %%", cg_irq.get_coverage()), UVM_LOW)
    end
  endfunction

endclass
