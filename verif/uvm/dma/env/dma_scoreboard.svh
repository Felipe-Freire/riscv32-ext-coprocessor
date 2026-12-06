// End-to-end reference model and scoreboard for dma_top (DMA-01 to DMA-07).
//
// Captures register writes synchronously at wr_fire (AW && W) so expected AXI4 bursts are always
// queued before the DMA can issue its first AR/AW, even when AXI4-Lite BREADY is delayed.
// Captures read expectations at ar_fire (AR) and checks every completed AXI4-Lite transaction on
// axil_agt.mon.ap.
//
// Checks:
//   - Register map responses (OKAY for 0x00..0x5C, SLVERR for ch==3 and >=0x80), WSTRB byte
//     masking, START reads as 0, reserved bits read as 0, writes ignored while BUSY, W1C clearing
//     and hardware DONE/ERR priority over same-cycle W1C.
//   - Zero-length / zero-count starts: 0 bursts, 0 stream beats, BUSY must NOT stay stuck high.
//   - Exact 3D burst sequence per channel (addr with low 4 bits masked, len, size=16B, burst=INCR,
//     ID, 4 KiB splitting, MaxBurstBeats=16).
//   - Ch0 (A) and Ch1 (B): bit-exact 128b -> 64b unpacking (low half first, odd 8B row drop of
//     high half) against every OKAY R beat, error abort semantics, and no stray beats.
//   - Ch2 (C): bit-exact 128b C stream -> AXI4 W data matching, WSTRB==0xFFFF, detection of
//     unexpected excess C-stream beats (e.g. consumed past configured transfer length), and error
//     abort cleanup.
//   - Level-sensitive irq_o pin check and full reset recovery across mid-run async resets.

`uvm_analysis_imp_decl(_dma_axil)
`uvm_analysis_imp_decl(_dma_axi)
`uvm_analysis_imp_decl(_dma_a)
`uvm_analysis_imp_decl(_dma_b)
`uvm_analysis_imp_decl(_dma_c)

class dma_scoreboard extends uvm_component;

  uvm_analysis_imp_dma_axil #(axil_item, dma_scoreboard) axil_export;
  uvm_analysis_imp_dma_axi  #(axi_item,  dma_scoreboard) axi_export;
  uvm_analysis_imp_dma_a    #(axis_item, dma_scoreboard) a_export;
  uvm_analysis_imp_dma_b    #(axis_item, dma_scoreboard) b_export;
  uvm_analysis_imp_dma_c    #(axis_item, dma_scoreboard) c_export;

  dma_env_cfg  cfg;
  dma_coverage cov;

  // Shadow register file (updated synchronously at wr_fire / completion / reset)
  bit [31:0]   sh_addr[3];
  bit [31:0]   sh_len[3];
  bit [31:0]   sh_cnt1[3];
  bit [31:0]   sh_stride1[3];
  bit [31:0]   sh_cnt2[3];
  bit [31:0]   sh_stride2[3];
  bit          sh_irq_en[3];
  bit          sh_busy[3];
  bit          sh_done[3];
  bit          sh_err[3];
  bit          ever_completed[3];
  bit          last_was_err[3];
  bit          last_was_decerr[3];

  // Expected AXI4-Lite read/write responses queued at ar_fire / wr_fire
  typedef struct {
    bit [11:0] addr;
    bit [1:0]  exp_resp;
  } exp_axil_wr_t;

  typedef struct {
    bit [11:0] addr;
    bit [1:0]  exp_resp;
    bit [31:0] exp_data;
    bit        is_status;
  } exp_axil_rd_t;

  exp_axil_wr_t exp_wr_q[$];
  exp_axil_rd_t exp_rd_q[$];

  // Expected AXI4 burst queues per channel (0=A, 1=B, 2=C)
  dma_exp_burst_t exp_burst_q[3][$];

  // Per-read-channel live R-beat unpack tracker (Ch0 & Ch1)
  typedef struct {
    bit          active;
    bit          err_seen;
    int unsigned     row_beats64_cfg;
    int unsigned     row_beats64_rem;
    longint unsigned r_beats_rem;
    bit              in_burst_err;
    bit [63:0]   exp_stream_q[$];
  } rd_track_t;

  rd_track_t rd_trk[2];
  bit [7:0]  last_r_id;
  bit        have_last_r_id;

  // Ch2 write-stream tracker
  bit              ch2_active;
  longint unsigned ch2_exp_beats128;
  longint unsigned ch2_got_beats128;
  bit [127:0]      ch2_data_q[$];

  // Counters
  int unsigned n_reg_wr, n_reg_rd, n_slverr, n_busy_wr;
  int unsigned n_jobs[3], n_zero_jobs[3], n_rd_bursts[2], n_wr_bursts;
  int unsigned n_a_beats, n_b_beats, n_c_beats;
  int unsigned n_done[3], n_err[3], n_resets;

  `uvm_component_utils(dma_scoreboard)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    axil_export = new("axil_export", this);
    axi_export  = new("axi_export", this);
    a_export    = new("a_export", this);
    b_export    = new("b_export", this);
    c_export    = new("c_export", this);
  endfunction

  function void reset_state(bit count_reset);
    for (int c = 0; c < 3; c++) begin
      sh_addr[c]         = '0;
      sh_len[c]          = '0;
      sh_cnt1[c]         = '0;
      sh_stride1[c]      = '0;
      sh_cnt2[c]         = '0;
      sh_stride2[c]      = '0;
      sh_irq_en[c]       = 1'b0;
      sh_busy[c]         = 1'b0;
      sh_done[c]         = 1'b0;
      sh_err[c]          = 1'b0;
      ever_completed[c]  = 1'b0;
      last_was_err[c]    = 1'b0;
      last_was_decerr[c] = 1'b0;
      exp_burst_q[c].delete();
    end
    for (int c = 0; c < 2; c++) begin
      rd_trk[c].active          = 1'b0;
      rd_trk[c].err_seen        = 1'b0;
      rd_trk[c].in_burst_err    = 1'b0;
      rd_trk[c].row_beats64_cfg = 0;
      rd_trk[c].row_beats64_rem = 0;
      rd_trk[c].r_beats_rem     = 0;
      rd_trk[c].exp_stream_q.delete();
    end
    have_last_r_id   = 1'b0;
    ch2_active       = 1'b0;
    ch2_exp_beats128 = 0;
    ch2_got_beats128 = 0;
    ch2_data_q.delete();
    exp_wr_q.delete();
    exp_rd_q.delete();
    if (count_reset) n_resets++;
  endfunction

  protected function bit [31:0] apply_strb(bit [31:0] old_v, bit [31:0] wdata, bit [3:0] strb);
    bit [31:0] res = old_v;
    for (int i = 0; i < 4; i++) begin
      if (strb[i]) res[8*i +: 8] = wdata[8*i +: 8];
    end
    return res;
  endfunction

  protected function dma_simul_e calc_simul(bit [2:0] active_mask);
    if (active_mask == 3'b111)                             return DmaSimulAll3;
    if (active_mask == 3'b011)                             return DmaSimulDualRd;
    if (active_mask[2] && (active_mask[0] || active_mask[1])) return DmaSimulRdWr;
    return DmaSimulSingle;
  endfunction

  protected function void check_multi_irq();
    int unsigned cnt = 0;
    for (int c = 0; c < 3; c++) begin
      if (sh_irq_en[c] && (sh_done[c] || sh_err[c])) cnt++;
    end
    if (cnt >= 2 && cov != null) cov.sample_irq_event(1'b1, 0);
  endfunction

  // ---- Cycle-accurate tracker for wr_fire, ar_fire, R beats, done/err and reset ----

  task run_phase(uvm_phase phase);
    bit          prev_rst_n = 1'b0;
    bit          had_activity = 1'b0;
    bit [2:0]    check_zero_busy_next = 3'b000;
    virtual axil_if axil = cfg.axil_cfg.vif;
    virtual axi_if  axi  = cfg.axi_cfg.vif;

    reset_state(1'b0);

    forever begin
      @(axil.cb);
      if (axil.cb.rst_ni !== 1'b1 || axil.rst_ni !== 1'b1) begin
        if (prev_rst_n && had_activity) reset_state(1'b1);
        else                            reset_state(1'b0);
        prev_rst_n           = 1'b0;
        check_zero_busy_next = 3'b000;
        continue;
      end
      prev_rst_n = 1'b1;

      // Verify zero-length start did not leave BUSY stuck on the following cycle (RTL mode).
      if (!cfg.gls) begin
        for (int c = 0; c < 3; c++) begin
          if (check_zero_busy_next[c] && cfg.tb_vif.cb.dma_busy[c]) begin
            `uvm_error("DMA_SCB", $sformatf(
              "ch%0d zero-length/zero-count START left BUSY stuck high (dma_busy=%3b)",
              c, cfg.tb_vif.cb.dma_busy))
          end
        end
        check_zero_busy_next = 3'b000;

        // Verify interrupt pin matches shadow state before this edge's updates.
        begin
          bit exp_irq = 1'b0;
          for (int c = 0; c < 3; c++) exp_irq |= (sh_irq_en[c] && (sh_done[c] || sh_err[c]));
          if (cfg.tb_vif.cb.irq_o !== exp_irq) begin
            `uvm_error("DMA_SCB", $sformatf(
              "irq_o mismatch: got %b expected %b (irq_en=%b%b%b done=%b%b%b err=%b%b%b)",
              cfg.tb_vif.cb.irq_o, exp_irq,
              sh_irq_en[2], sh_irq_en[1], sh_irq_en[0],
              sh_done[2], sh_done[1], sh_done[0],
              sh_err[2], sh_err[1], sh_err[0]))
          end
        end
      end

      // 1. Sample AR on AXI4-Lite (capture expected read value BEFORE this cycle's writes apply)
      if (axil.cb.arvalid && axil.cb.arready) begin
        exp_axil_rd_t er;
        bit [11:0]    raw_a = axil.cb.araddr[11:0];
        bit [11:0]    off   = {raw_a[11:2], 2'b00};
        int unsigned  ch    = off[6:5];
        bit [4:0]     roff  = off[4:0];
        bit           known = (off[11:7] == 5'd0) && (ch < 3);
        had_activity = 1'b1;
        er.addr      = raw_a;
        er.exp_resp  = known ? 2'b00 : 2'b10;
        er.exp_data  = 32'h0;
        er.is_status = 1'b0;
        if (known) begin
          case (roff)
            5'h00: er.exp_data = sh_addr[ch];
            5'h04: er.exp_data = sh_len[ch];
            5'h08: er.exp_data = sh_cnt1[ch];
            5'h0C: er.exp_data = sh_stride1[ch];
            5'h10: er.exp_data = sh_cnt2[ch];
            5'h14: er.exp_data = sh_stride2[ch];
            5'h18: er.exp_data = {30'd0, sh_irq_en[ch], 1'b0}; // START always reads 0
            5'h1C: begin
              er.exp_data  = {29'd0, sh_err[ch], sh_done[ch], sh_busy[ch]};
              er.is_status = 1'b1;
            end
          endcase
          if (cov != null) cov.sample_reg(ch, roff, 1'b0, 4'h0, |raw_a[1:0]);
        end else begin
          n_slverr++;
          if (cov != null) cov.sample_slverr(1'b0, (off[11:7] == 5'd0 && ch == 3));
        end
        exp_rd_q.push_back(er);
      end

      // 2. Sample AXI4 R beats directly so expected 64-bit A/B stream beats are queued immediately
      if (axi.cb.r_valid && axi.cb.r_ready) begin
        int unsigned id = axi.cb.r_id[0];
        if (have_last_r_id && axi.cb.r_id != last_r_id && cov != null) begin
          cov.sample_r_interleave();
        end
        last_r_id      = axi.cb.r_id;
        have_last_r_id = 1'b1;

        if (rd_trk[id].active) begin
          if (rd_trk[id].r_beats_rem > 0) rd_trk[id].r_beats_rem--;
          if (axi.cb.r_resp != 2'b00) begin
            rd_trk[id].in_burst_err = 1'b1;
            rd_trk[id].err_seen     = 1'b1;
          end else if (!rd_trk[id].in_burst_err) begin
            // Low half [63:0] always emitted first
            rd_trk[id].exp_stream_q.push_back(axi.cb.r_data[63:0]);
            if (rd_trk[id].row_beats64_rem == 1) begin
              // Odd 8-byte end of row: high half discarded, reload counter for next row
              rd_trk[id].row_beats64_rem = rd_trk[id].row_beats64_cfg;
            end else begin
              rd_trk[id].row_beats64_rem--;
              rd_trk[id].exp_stream_q.push_back(axi.cb.r_data[127:64]);
              if (rd_trk[id].row_beats64_rem == 1) begin
                rd_trk[id].row_beats64_rem = rd_trk[id].row_beats64_cfg;
              end else begin
                rd_trk[id].row_beats64_rem--;
              end
            end
          end
          if (axi.cb.r_last) begin
            rd_trk[id].in_burst_err = 1'b0;
          end
        end
      end

      // 3. Process hardware DONE/ERR pulses alongside AXI4-Lite wr_fire (same-cycle semantics)
      begin
        bit           wr_fire = axil.cb.awvalid && axil.cb.awready && axil.cb.wvalid && axil.cb.wready;
        bit [11:0]    raw_a   = axil.cb.awaddr[11:0];
        bit [11:0]    off     = {raw_a[11:2], 2'b00};
        int unsigned  wr_ch   = off[6:5];
        bit [4:0]     roff    = off[4:0];
        bit           known   = (off[11:7] == 5'd0) && (wr_ch < 3);
        bit [31:0]    wdata   = axil.cb.wdata;
        bit [3:0]     wstrb   = axil.cb.wstrb;
        bit [2:0]     done_p  = cfg.gls ? 3'b000 : cfg.tb_vif.cb.ch_done;
        bit [2:0]     err_p   = cfg.gls ? 3'b000 : cfg.tb_vif.cb.ch_err;
        bit [2:0]     start_p = 3'b000;
        bit [2:0]     busy_now;

        for (int c = 0; c < 3; c++) busy_now[c] = cfg.gls ? sh_busy[c] : cfg.tb_vif.cb.dma_busy[c];

        if (wr_fire) begin
          exp_axil_wr_t ew;
          had_activity = 1'b1;
          ew.addr      = raw_a;
          ew.exp_resp  = known ? 2'b00 : 2'b10;
          exp_wr_q.push_back(ew);
          if (!known) begin
            n_slverr++;
            if (cov != null) cov.sample_slverr(1'b1, (off[11:7] == 5'd0 && wr_ch == 3));
          end else begin
            if (cov != null) cov.sample_reg(wr_ch, roff, 1'b1, wstrb, |raw_a[1:0]);
            if (roff == 5'h18 && wstrb[0] && wdata[0] && !busy_now[wr_ch]) begin
              start_p[wr_ch] = 1'b1;
            end
          end
        end

        for (int c = 0; c < 3; c++) begin
          bit ch_wr    = wr_fire && known && (wr_ch == c);
          bit done_clr = ch_wr && (roff == 5'h1C) && wstrb[0] && wdata[1];
          bit err_clr  = ch_wr && (roff == 5'h1C) && wstrb[0] && wdata[2];
          bit is_zero  = (sh_len[c] == 0) || (sh_cnt1[c] == 0) || (sh_cnt2[c] == 0);
          bit prev_en  = sh_irq_en[c];
          bit pend_now = sh_done[c] || sh_err[c];

          if (ch_wr && roff == 5'h1C && wstrb[0] && cov != null) begin
            cov.sample_w1c({wdata[2], wdata[1]}, 1'b0, 1'b0);
          end
          if (done_p[c] && done_clr && cov != null) cov.sample_w1c_race(1'b1, 1'b0);
          if (err_p[c]  && err_clr  && cov != null) cov.sample_w1c_race(1'b0, 1'b1);

          // Sample BUSY write-ignore attempts
          if (ch_wr && busy_now[c] && roff != 5'h1C) begin
            n_busy_wr++;
            if (cov != null) cov.sample_busy_wr(c, roff, (roff == 5'h18 && wstrb[0] && wdata[0]));
          end

          // Config registers & IRQ_EN update when !BUSY
          if (ch_wr && !busy_now[c]) begin
            case (roff)
              5'h00: sh_addr[c]    = apply_strb(sh_addr[c],    wdata, wstrb);
              5'h04: sh_len[c]     = apply_strb(sh_len[c],     wdata, wstrb);
              5'h08: sh_cnt1[c]    = apply_strb(sh_cnt1[c],    wdata, wstrb);
              5'h0C: sh_stride1[c] = apply_strb(sh_stride1[c], wdata, wstrb);
              5'h10: sh_cnt2[c]    = apply_strb(sh_cnt2[c],    wdata, wstrb);
              5'h14: sh_stride2[c] = apply_strb(sh_stride2[c], wdata, wstrb);
              5'h18: begin
                if (wstrb[0]) begin
                  sh_irq_en[c] = wdata[1];
                  if (pend_now && !start_p[c] && cov != null) begin
                    if (!prev_en && sh_irq_en[c]) cov.sample_irq_event(1'b0, 1);
                    if (prev_en && !sh_irq_en[c]) cov.sample_irq_event(1'b0, 2);
                  end
                end
              end
              default: ;
            endcase
          end

          // Accepted START
          if (start_p[c]) begin
            dma_exp_burst_t bursts[$];
            bit             any_4k;
            bit [2:0]       act_mask = busy_now | (3'b001 << c);
            if (cov != null && (sh_done[c] || sh_err[c])) begin
              cov.sample_w1c(2'b00, sh_done[c], sh_err[c]);
            end
            n_jobs[c]++;
            if (ever_completed[c] && cov != null) cov.sample_b2b(c);
            dma_job::predict_bursts(sh_addr[c], sh_len[c], sh_cnt1[c], sh_stride1[c],
                                    sh_cnt2[c], sh_stride2[c], bursts, any_4k);
            if (cov != null) begin
              cov.sample_cfg(c, sh_addr[c], sh_len[c], sh_cnt1[c], sh_stride1[c],
                             sh_cnt2[c], sh_stride2[c], sh_irq_en[c], any_4k,
                             calc_simul(act_mask));
            end
            if (is_zero) begin
              n_zero_jobs[c]++;
              check_zero_busy_next[c] = 1'b1;
              if (cfg.gls) begin
                sh_busy[c] = 1'b0;
                sh_done[c] = 1'b1;
                sh_err[c]  = 1'b0;
              end
            end else begin
              exp_burst_q[c] = bursts;
              if (c < 2) begin
                rd_trk[c].active          = 1'b1;
                rd_trk[c].err_seen        = 1'b0;
                rd_trk[c].in_burst_err    = 1'b0;
                rd_trk[c].row_beats64_cfg = dma_job::row_beats64_of(sh_len[c]);
                rd_trk[c].row_beats64_rem = rd_trk[c].row_beats64_cfg;
                rd_trk[c].r_beats_rem     = longint'(dma_job::row_beats128_of(sh_len[c])) *
                                            longint'(sh_cnt1[c]) * longint'(sh_cnt2[c]);
                rd_trk[c].exp_stream_q.delete();
              end else begin
                ch2_active       = 1'b1;
                ch2_exp_beats128 = longint'(dma_job::row_beats128_of(sh_len[2])) *
                                   longint'(sh_cnt1[2]) * longint'(sh_cnt2[2]);
                ch2_got_beats128 = 0;
                ch2_data_q.delete();
              end
              sh_busy[c] = 1'b1;
              sh_done[c] = 1'b0;
              sh_err[c]  = 1'b0;
            end
          end

          // Shadow BUSY / DONE / ERR transitions from RTL pulses
          if (!cfg.gls) begin
            if (done_p[c] || err_p[c]) begin
              sh_busy[c] = 1'b0;
            end
            if (done_p[c]) begin
              sh_done[c] = 1'b1;
              if (start_p[c]) sh_err[c] = 1'b0;
              n_done[c]++;
              ever_completed[c] = 1'b1;
              if (last_was_err[c] && cov != null) cov.sample_recovery(c, last_was_decerr[c]);
              last_was_err[c] = 1'b0;
              if (cov != null) cov.sample_outcome(c, sh_irq_en[c], 1'b0);
              if (exp_burst_q[c].size() != 0) begin
                `uvm_error("DMA_SCB", $sformatf(
                  "ch%0d asserted DONE with %0d expected AXI4 burst(s) still missing",
                  c, exp_burst_q[c].size()))
                exp_burst_q[c].delete();
              end
              if (c < 2) begin
                if (rd_trk[c].exp_stream_q.size() != 0) begin
                  `uvm_error("DMA_SCB", $sformatf(
                    "ch%0d asserted DONE with %0d expected 64b stream beat(s) undelivered",
                    c, rd_trk[c].exp_stream_q.size()))
                  rd_trk[c].exp_stream_q.delete();
                end
                rd_trk[c].active = 1'b0;
              end else begin
                if (ch2_data_q.size() != 0) begin
                  `uvm_error("DMA_SCB", $sformatf(
                    "ch2 asserted DONE with %0d buffered C beat(s) unwritten", ch2_data_q.size()))
                  ch2_data_q.delete();
                end
                ch2_active = 1'b0;
              end
            end else if (done_clr) begin
              sh_done[c] = 1'b0;
            end

            if (err_p[c]) begin
              sh_err[c] = 1'b1;
              n_err[c]++;
              ever_completed[c] = 1'b1;
              last_was_err[c]   = 1'b1;
              if (cov != null) cov.sample_outcome(c, sh_irq_en[c], 1'b1);
              exp_burst_q[c].delete();
              if (c < 2) begin
                // RdErrDone flushes any unpopped pre-error beats from FIFO.
                rd_trk[c].exp_stream_q.delete();
                rd_trk[c].active   = 1'b0;
                rd_trk[c].err_seen = 1'b0;
              end else begin
                ch2_data_q.delete();
                ch2_active = 1'b0;
              end
            end else if (err_clr) begin
              sh_err[c] = 1'b0;
            end
          end else begin
            // GLS mode: W1C updates only (DONE/ERR updated on AXI completion)
            if (done_clr && !start_p[c]) sh_done[c] = 1'b0;
            if (err_clr  && !start_p[c]) sh_err[c]  = 1'b0;
          end
        end

        check_multi_irq();
      end
    end
  endtask

  // ---- Analysis port handlers ----

  function void write_dma_axil(axil_item t);
    if (t.kind == AxilWrite) begin
      n_reg_wr++;
      if (exp_wr_q.size() == 0) begin
        `uvm_error("DMA_SCB", $sformatf("unexpected AXI4-Lite write: %s", t.convert2string()))
        return;
      end
      begin
        exp_axil_wr_t ew = exp_wr_q.pop_front();
        if (t.resp !== ew.exp_resp) begin
          `uvm_error("DMA_SCB", $sformatf(
            "AXI4-Lite write 0x%03h resp=%0d, expected %0d", ew.addr, t.resp, ew.exp_resp))
        end
      end
    end else begin
      n_reg_rd++;
      if (exp_rd_q.size() == 0) begin
        `uvm_error("DMA_SCB", $sformatf("unexpected AXI4-Lite read: %s", t.convert2string()))
        return;
      end
      begin
        exp_axil_rd_t er = exp_rd_q.pop_front();
        if (t.resp !== er.exp_resp) begin
          `uvm_error("DMA_SCB", $sformatf(
            "AXI4-Lite read 0x%03h resp=%0d, expected %0d", er.addr, t.resp, er.exp_resp))
        end else if (er.exp_resp == 2'b00) begin
          if (!cfg.gls) begin
            if (t.data !== er.exp_data) begin
              `uvm_error("DMA_SCB", $sformatf(
                "AXI4-Lite read 0x%03h data=0x%08h, expected 0x%08h", er.addr, t.data, er.exp_data))
            end
          end else if (!er.is_status && t.data !== er.exp_data) begin
            `uvm_error("DMA_SCB", $sformatf(
              "AXI4-Lite read 0x%03h data=0x%08h, expected 0x%08h", er.addr, t.data, er.exp_data))
          end
        end
      end
    end
  endfunction

  function void write_dma_axi(axi_item t);
    if (t.kind == AxiRead) begin
      int unsigned ch = t.id;
      bit [1:0]    first_err_resp = 2'b00;
      int          first_err_idx  = -1;
      int unsigned err_count      = 0;
      dma_exp_burst_t exp;

      if (ch > 1) begin
        `uvm_error("DMA_SCB", $sformatf("illegal AXI4 read ID %0d: %s", ch, t.convert2string()))
        return;
      end
      n_rd_bursts[ch]++;
      if (exp_burst_q[ch].size() == 0) begin
        `uvm_error("DMA_SCB", $sformatf("ch%0d unexpected AXI4 read burst: %s", ch, t.convert2string()))
        return;
      end
      exp = exp_burst_q[ch].pop_front();
      if (t.addr !== exp.addr || t.len !== exp.len || t.size !== 3'd4 || t.burst !== 2'b01) begin
        `uvm_error("DMA_SCB", $sformatf(
          "ch%0d AXI4 read mismatch: got addr=0x%08h len=%0d size=%0d burst=%0d, expected addr=0x%08h len=%0d size=4 burst=1",
          ch, t.addr, t.len, t.size, t.burst, exp.addr, exp.len))
      end

      foreach (t.resp[i]) begin
        if (t.resp[i] != 2'b00) begin
          if (first_err_idx < 0) begin
            first_err_idx  = i;
            first_err_resp = t.resp[i];
          end
          err_count++;
        end
      end
      if (cov != null) cov.sample_axi(ch, t.len, first_err_resp, exp.split_4k, exp.rem_to_4k);
      if (err_count > 0) begin
        last_was_decerr[ch] = (first_err_resp == 2'b11);
        if (cov != null) begin
          if (t.len == 0)                           cov.sample_rd_err_pos(0);
          else if (err_count == t.len + 1)          cov.sample_rd_err_pos(4);
          else if (first_err_idx == 0)              cov.sample_rd_err_pos(1);
          else if (first_err_idx == int'(t.len))    cov.sample_rd_err_pos(3);
          else                                      cov.sample_rd_err_pos(2);
        end
        // Cancel remaining bursts on error; RdErrDone will pulse ch_err next cycle.
        exp_burst_q[ch].delete();
        if (cfg.gls) begin
          virtual axis_if svif = (ch == 0) ? cfg.a_cfg.vif : cfg.b_cfg.vif;
          sh_busy[ch] = 1'b0;
          sh_err[ch]  = 1'b1;
          if (svif.cb.tvalid && !svif.cb.tready && rd_trk[ch].exp_stream_q.size() > 0) begin
            // RdErrDone holds the single already-offered beat until its handshake completes.
            while (rd_trk[ch].exp_stream_q.size() > 1) void'(rd_trk[ch].exp_stream_q.pop_back());
          end else begin
            rd_trk[ch].exp_stream_q.delete();
          end
          rd_trk[ch].r_beats_rem = 0;
          rd_trk[ch].active      = 1'b0;
        end
      end
    end else begin
      dma_exp_burst_t exp;
      bit [1:0]       bresp = (t.resp.size() > 0) ? t.resp[0] : 2'b00;
      n_wr_bursts++;
      if (t.id != 0) begin
        `uvm_error("DMA_SCB", $sformatf("ch2 unexpected AXI4 write ID %0d", t.id))
      end
      if (exp_burst_q[2].size() == 0) begin
        `uvm_error("DMA_SCB", $sformatf("ch2 unexpected AXI4 write burst: %s", t.convert2string()))
        return;
      end
      exp = exp_burst_q[2].pop_front();
      if (t.addr !== exp.addr || t.len !== exp.len || t.size !== 3'd4 || t.burst !== 2'b01) begin
        `uvm_error("DMA_SCB", $sformatf(
          "ch2 AXI4 write mismatch: got addr=0x%08h len=%0d size=%0d burst=%0d, expected addr=0x%08h len=%0d size=4 burst=1",
          t.addr, t.len, t.size, t.burst, exp.addr, exp.len))
      end
      foreach (t.data[i]) begin
        if (t.strb[i] !== 16'hFFFF) begin
          `uvm_error("DMA_SCB", $sformatf(
            "ch2 beat %0d WSTRB=0x%04h, expected 0xFFFF", i, t.strb[i]))
        end
        if (ch2_data_q.size() == 0) begin
          `uvm_error("DMA_SCB", $sformatf(
            "ch2 AXI4 write beat %0d with no matching C-stream beat (addr=0x%08h)",
            i, t.beat_addr(i)))
        end else begin
          bit [127:0] exp_d = ch2_data_q.pop_front();
          if (t.data[i] !== exp_d) begin
            `uvm_error("DMA_SCB", $sformatf(
              "ch2 data mismatch at addr=0x%08h: got 0x%032h, expected 0x%032h",
              t.beat_addr(i), t.data[i], exp_d))
          end
        end
      end
      if (cov != null) cov.sample_axi(2, t.len, bresp, exp.split_4k, exp.rem_to_4k);
      if (bresp != 2'b00) begin
        last_was_decerr[2] = (bresp == 2'b11);
        exp_burst_q[2].delete();
        ch2_data_q.delete();
        ch2_active = 1'b0;
        if (cfg.gls) begin
          sh_busy[2] = 1'b0;
          sh_err[2]  = 1'b1;
        end
      end else if (cfg.gls && exp_burst_q[2].size() == 0) begin
        sh_busy[2] = 1'b0;
        sh_done[2] = 1'b1;
        ch2_active = 1'b0;
      end
    end
  endfunction

  protected function void check_ab_beat(int unsigned ch, axis_item t);
    bit [63:0] got = t.data[63:0];
    if (cov != null) cov.sample_stream_ab(ch, t.stall);
    if (rd_trk[ch].exp_stream_q.size() == 0) begin
      `uvm_error("DMA_SCB", $sformatf(
        "ch%0d unexpected 64b stream beat 0x%016h", ch, got))
    end else begin
      bit [63:0] exp = rd_trk[ch].exp_stream_q.pop_front();
      if (got !== exp) begin
        `uvm_error("DMA_SCB", $sformatf(
          "ch%0d stream beat mismatch: got 0x%016h, expected 0x%016h", ch, got, exp))
      end
    end
    if (cfg.gls && rd_trk[ch].active && rd_trk[ch].r_beats_rem == 0 &&
        rd_trk[ch].exp_stream_q.size() == 0) begin
      sh_busy[ch]       = 1'b0;
      sh_done[ch]       = 1'b1;
      rd_trk[ch].active = 1'b0;
    end
  endfunction

  function void write_dma_a(axis_item t);
    n_a_beats++;
    check_ab_beat(0, t);
  endfunction

  function void write_dma_b(axis_item t);
    n_b_beats++;
    check_ab_beat(1, t);
  endfunction

  function void write_dma_c(axis_item t);
    n_c_beats++;
    if (cov != null) cov.sample_stream_c(t.gap, t.stall);
    ch2_got_beats128++;
    if (!ch2_active || ch2_got_beats128 > ch2_exp_beats128) begin
      `uvm_error("DMA_SCB", $sformatf(
        "ch2 accepted excess/unexpected C-stream beat #%0d (expected %0d, active=%0b, data=0x%032h)",
        ch2_got_beats128, ch2_exp_beats128, ch2_active, t.data[127:0]))
      return;
    end
    ch2_data_q.push_back(t.data[127:0]);
  endfunction

  function void check_phase(uvm_phase phase);
    if (exp_wr_q.size() != 0 || exp_rd_q.size() != 0) begin
      `uvm_error("DMA_SCB", $sformatf(
        "unfinished AXI4-Lite expectations at end: wr=%0d rd=%0d", exp_wr_q.size(), exp_rd_q.size()))
    end
    for (int c = 0; c < 3; c++) begin
      if (exp_burst_q[c].size() != 0) begin
        `uvm_error("DMA_SCB", $sformatf(
          "ch%0d still has %0d expected AXI4 burst(s) at end of test", c, exp_burst_q[c].size()))
      end
      if (!cfg.gls && cfg.tb_vif.cb.dma_busy[c]) begin
        `uvm_error("DMA_SCB", $sformatf("ch%0d still BUSY at end of test", c))
      end
    end
    for (int c = 0; c < 2; c++) begin
      if (rd_trk[c].exp_stream_q.size() != 0) begin
        `uvm_error("DMA_SCB", $sformatf(
          "ch%0d still has %0d expected 64b stream beat(s) at end of test",
          c, rd_trk[c].exp_stream_q.size()))
      end
    end
    if (ch2_data_q.size() != 0) begin
      `uvm_error("DMA_SCB", $sformatf(
        "ch2 still has %0d expected 128b write beat(s) at end of test", ch2_data_q.size()))
    end
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("DMA_SCB", $sformatf(
      "regs wr=%0d rd=%0d slverr=%0d busy_wr=%0d | jobs=[%0d,%0d,%0d] zero=[%0d,%0d,%0d] | done=[%0d,%0d,%0d] err=[%0d,%0d,%0d] | axi rd=[%0d,%0d] wr=%0d | beats A=%0d B=%0d C=%0d | resets=%0d",
      n_reg_wr, n_reg_rd, n_slverr, n_busy_wr,
      n_jobs[0], n_jobs[1], n_jobs[2], n_zero_jobs[0], n_zero_jobs[1], n_zero_jobs[2],
      n_done[0], n_done[1], n_done[2], n_err[0], n_err[1], n_err[2],
      n_rd_bursts[0], n_rd_bursts[1], n_wr_bursts, n_a_beats, n_b_beats, n_c_beats, n_resets),
      UVM_LOW)
  endfunction

endclass
