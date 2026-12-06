// Reports each completed OBI access (at its response) with the delays it actually saw.

class obi_monitor extends uvm_monitor;

  obi_agent_cfg                cfg;
  uvm_analysis_port #(obi_item) ap;

  `uvm_component_utils(obi_monitor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  task run_phase(uvm_phase phase);
    virtual obi_if vif = cfg.vif;
    obi_item       pend;
    int unsigned   wait_cnt, rsp_cnt;
    forever begin
      @(vif.mon_cb);
      if (!vif.rst_ni) begin
        pend     = null;
        wait_cnt = 0;
        continue;
      end
      if (pend != null) begin
        if (vif.mon_cb.rvalid) begin
          pend.rdata   = vif.mon_cb.rdata;
          pend.rsp_err = vif.mon_cb.err;
          pend.rsp_delay = rsp_cnt;
          ap.write(pend);
          pend = null;
        end else begin
          rsp_cnt++;
        end
      end
      if (vif.mon_cb.req && vif.mon_cb.gnt) begin
        pend           = obi_item::type_id::create("obi_item");
        pend.addr      = vif.mon_cb.addr;
        pend.we        = vif.mon_cb.we;
        pend.be        = vif.mon_cb.be;
        pend.wdata     = vif.mon_cb.wdata;
        pend.gnt_delay = wait_cnt;
        wait_cnt       = 0;
        rsp_cnt        = 0;
      end else if (vif.mon_cb.req) begin
        wait_cnt++;
      end
    end
  endtask

endclass
