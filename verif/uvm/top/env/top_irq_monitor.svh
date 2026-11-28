// The interrupts of soc_top at the core (top_irq_if, which also asserts that each one is taken, in
// time and only for a line that was high): counts them for the tests and covers how they came.
//   cg_irq  which line, both pending at once, cycles from pending to taken, held back by a load or
//           store in flight (rv32_csr irq_allowed_i), a line raised while masked
class top_irq_monitor extends uvm_monitor;

  top_env_cfg  cfg;
  int unsigned taken_timer, taken_external, rises_timer, rises_external;

  bit          take_ext, both, blocked_seen, masked_rise;
  int unsigned latency;

  covergroup cg_irq;
    cp_kind:    coverpoint take_ext { bins timer = {0}; bins external = {1}; }
    cp_both:    coverpoint both;
    cp_latency: coverpoint latency { bins now = {[0:1]}; bins short_ = {[2:4]}; bins long_ = {[5:$]}; }
    cp_blocked: coverpoint blocked_seen;
    cp_masked:  coverpoint masked_rise;
    x_kind_blocked: cross cp_kind, cp_blocked;
    x_kind_latency: cross cp_kind, cp_latency;
  endgroup

  `uvm_component_utils(top_irq_monitor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_irq = new();
  endfunction

  task run_phase(uvm_phase phase);
    virtual top_irq_if vif = cfg.irq_vif;
    bit prev_timer = 0, prev_ext = 0, pending;
    int unsigned wait_cycles = 0;
    forever begin
      @(vif.cb);
      if (vif.cb.rst_ni !== 1'b1) begin
        prev_timer = 0;
        prev_ext   = 0;
        continue;
      end
      if (vif.cb.irq_timer && !prev_timer) begin
        rises_timer++;
        if (!(vif.cb.mie && vif.cb.mtie)) masked_rise = 1'b1;
      end
      if (vif.cb.irq_external && !prev_ext) begin
        rises_external++;
        if (!(vif.cb.mie && vif.cb.meie)) masked_rise = 1'b1;
      end
      prev_timer = vif.cb.irq_timer;
      prev_ext   = vif.cb.irq_external;

      pending = vif.cb.mie && ((vif.cb.mtie && vif.cb.irq_timer) ||
                               (vif.cb.meie && vif.cb.irq_external));
      if (vif.cb.irq_take) begin
        take_ext = vif.cb.take_external;
        both     = vif.cb.mtie && vif.cb.irq_timer && vif.cb.meie && vif.cb.irq_external;
        latency  = wait_cycles;
        if (take_ext) taken_external++;
        else          taken_timer++;
        if (cfg.has_coverage) cg_irq.sample();
        wait_cycles  = 0;
        blocked_seen = 1'b0;
        masked_rise  = 1'b0;
      end else if (pending) begin
        wait_cycles++;
        if (vif.cb.blocked) blocked_seen = 1'b1;
      end else begin
        wait_cycles = 0;
      end
    end
  endtask

  function void report_phase(uvm_phase phase);
    `uvm_info("IRQ", $sformatf("interrupts taken: timer %0d, external %0d (lines raised %0d, %0d)",
                               taken_timer, taken_external, rises_timer, rises_external), UVM_LOW)
  endfunction

endclass
