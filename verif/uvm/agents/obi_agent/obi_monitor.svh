// Rebuilds each access from the handshakes: the request at gnt, completed by the next rvalid (the
// port answers in order). Accesses granted on the edge of a reset are dropped.
class obi_monitor extends uvm_monitor;

  obi_agent_cfg                 cfg;
  uvm_analysis_port #(obi_item) ap;
  obi_item                      pending[$];

  `uvm_component_utils(obi_monitor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
  endfunction

  task run_phase(uvm_phase phase);
    obi_item     t;
    int unsigned wait_gnt = 0;
    forever begin
      @(cfg.vif.cb);
      if (cfg.vif.cb.rst_ni !== 1'b1 || cfg.vif.rst_ni !== 1'b1) begin
        pending.delete();
        wait_gnt = 0;
        continue;
      end
      foreach (pending[i]) pending[i].rsp_wait++;
      if (cfg.vif.cb.rvalid) begin
        if (pending.size() == 0) begin
          `uvm_error("OBI_MON", $sformatf("%s: rvalid with no access outstanding", get_full_name()))
        end else begin
          t           = pending.pop_front();
          t.rdata     = cfg.vif.cb.rdata;
          t.err       = cfg.vif.cb.err;
          t.rsp_err   = cfg.vif.cb.err;
          t.rsp_delay = (t.rsp_wait > 0) ? (t.rsp_wait - 1) : 0;
          if (!t.we && !t.err && $isunknown(cfg.vif.cb.rdata)) begin
            `uvm_error("OBI_MON", $sformatf("%s: read of 0x%08h answered X", get_full_name(), t.addr))
          end
          `uvm_info("OBI_MON", t.convert2string(), UVM_HIGH)
          ap.write(t);
        end
      end
      if (cfg.vif.cb.req && cfg.vif.cb.gnt) begin
        t           = obi_item::type_id::create("t");
        t.addr      = cfg.vif.cb.addr;
        t.we        = cfg.vif.cb.we;
        t.be        = cfg.vif.cb.be;
        t.wdata     = cfg.vif.cb.wdata;
        t.gnt_wait  = wait_gnt;
        t.gnt_delay = wait_gnt;
        t.req_time  = $time;
        pending.push_back(t);
        wait_gnt = 0;
      end else if (cfg.vif.cb.req) begin
        wait_gnt++;
      end
    end
  endtask

  // Accesses still outstanding at the end: the port never answered everything it granted.
  function void check_phase(uvm_phase phase);
    if (cfg.check_idle_at_end && pending.size() != 0) begin
      `uvm_error("OBI_MON", $sformatf("%s: %0d access(es) still outstanding at the end",
                                      get_full_name(), pending.size()))
    end
  endfunction

endclass
