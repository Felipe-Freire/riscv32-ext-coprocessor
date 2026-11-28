// Rebuilds AXI4 bursts from the handshakes. Writes: the W bursts follow the order of the AWs (AXI4
// has no WID), and a B answers the oldest complete write of its ID. Reads: R beats are collected
// per ID, in the order of the ARs of that ID. Checked here: the W beats of a burst against its
// length and WLAST, RLAST on the last beat, and B and R only for outstanding IDs.
class axi_monitor extends uvm_monitor;

  axi_agent_cfg                 cfg;
  uvm_analysis_port #(axi_item) ap;

  `uvm_component_utils(axi_monitor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
  endfunction

  axi_item aw_q[$];          // AW taken, W burst not yet complete, in AW order
  axi_item wr_q[$];          // AW and W complete, waiting for B
  axi_item ar_q[8'hFF:0][$]; // AR taken, per ID, waiting for their R beats

  task run_phase(uvm_phase phase);
    bit [127:0] w_data[$];
    bit [15:0]  w_strb[$];
    axi_item    t;
    int         idx;
    forever begin
      @(cfg.vif.cb);
      if (cfg.vif.cb.rst_ni !== 1'b1 || cfg.vif.rst_ni !== 1'b1) begin
        aw_q.delete();
        wr_q.delete();
        foreach (ar_q[i]) ar_q[i].delete();
        w_data.delete();
        w_strb.delete();
        continue;
      end

      if (cfg.vif.cb.aw_valid && cfg.vif.cb.aw_ready) begin
        t            = axi_item::type_id::create("t");
        t.kind       = AxiWrite;
        t.id         = cfg.vif.cb.aw_id;
        t.addr       = cfg.vif.cb.aw_addr;
        t.len        = cfg.vif.cb.aw_len;
        t.size       = cfg.vif.cb.aw_size;
        t.burst      = cfg.vif.cb.aw_burst;
        t.start_time = $time;
        aw_q.push_back(t);
      end

      // W beats go to the oldest AW without its data; beats before their AW wait in w_data.
      if (cfg.vif.cb.w_valid && cfg.vif.cb.w_ready) begin
        w_data.push_back(cfg.vif.cb.w_data);
        w_strb.push_back(cfg.vif.cb.w_strb);
        if (cfg.vif.cb.w_last) begin
          if (aw_q.size() == 0) begin
            `uvm_error("AXI_MON", $sformatf("%s: W burst of %0d beats before its AW (not supported)",
                                            get_full_name(), w_data.size()))
          end else begin
            t = aw_q.pop_front();
            if (w_data.size() != t.len + 1) begin
              `uvm_error("AXI_MON", $sformatf("%s: %s has %0d W beats, WLAST at beat %0d",
                                              get_full_name(), t.convert2string(), t.len + 1,
                                              w_data.size()))
            end
            t.data = w_data;
            t.strb = w_strb;
            wr_q.push_back(t);
          end
          w_data.delete();
          w_strb.delete();
        end else if (aw_q.size() != 0 && w_data.size() > aw_q[0].len + 1) begin
          `uvm_error("AXI_MON", $sformatf("%s: %s: no WLAST on its last beat", get_full_name(),
                                          aw_q[0].convert2string()))
        end
      end

      if (cfg.vif.cb.b_valid && cfg.vif.cb.b_ready) begin
        idx = -1;
        foreach (wr_q[i]) begin
          if (wr_q[i].id == cfg.vif.cb.b_id) begin
            idx = i;
            break;
          end
        end
        if (idx < 0) begin
          `uvm_error("AXI_MON", $sformatf("%s: B for ID %0d with no complete write outstanding",
                                          get_full_name(), cfg.vif.cb.b_id))
        end else begin
          t = wr_q[idx];
          wr_q.delete(idx);
          t.resp.push_back(cfg.vif.cb.b_resp);
          t.end_time = $time;
          `uvm_info("AXI_MON", t.convert2string(), UVM_HIGH)
          ap.write(t);
        end
      end

      if (cfg.vif.cb.ar_valid && cfg.vif.cb.ar_ready) begin
        t            = axi_item::type_id::create("t");
        t.kind       = AxiRead;
        t.id         = cfg.vif.cb.ar_id;
        t.addr       = cfg.vif.cb.ar_addr;
        t.len        = cfg.vif.cb.ar_len;
        t.size       = cfg.vif.cb.ar_size;
        t.burst      = cfg.vif.cb.ar_burst;
        t.start_time = $time;
        ar_q[t.id].push_back(t);
      end

      if (cfg.vif.cb.r_valid && cfg.vif.cb.r_ready) begin
        bit [7:0] id = cfg.vif.cb.r_id;
        if (ar_q[id].size() == 0) begin
          `uvm_error("AXI_MON", $sformatf("%s: R for ID %0d with no read outstanding",
                                          get_full_name(), id))
        end else begin
          t = ar_q[id][0];
          t.data.push_back(cfg.vif.cb.r_data);
          t.strb.push_back('1);
          t.resp.push_back(cfg.vif.cb.r_resp);
          if (cfg.vif.cb.r_last != (t.data.size() == t.len + 1)) begin
            `uvm_error("AXI_MON", $sformatf("%s: %s: RLAST %0b at beat %0d of %0d", get_full_name(),
                                            t.convert2string(), cfg.vif.cb.r_last, t.data.size(),
                                            t.len + 1))
          end
          if (cfg.vif.cb.r_last || t.data.size() == t.len + 1) begin
            void'(ar_q[id].pop_front());
            t.end_time = $time;
            `uvm_info("AXI_MON", t.convert2string(), UVM_HIGH)
            ap.write(t);
          end
        end
      end
    end
  endtask

  // Bursts still open at the end: the port has not answered everything it took.
  function void check_phase(uvm_phase phase);
    int unsigned reads = 0;
    foreach (ar_q[i]) reads += ar_q[i].size();
    if (aw_q.size() + wr_q.size() + reads != 0) begin
      `uvm_error("AXI_MON", $sformatf("%s: %0d writes and %0d reads still open at the end",
                                      get_full_name(), aw_q.size() + wr_q.size(), reads))
    end
  endfunction

endclass
