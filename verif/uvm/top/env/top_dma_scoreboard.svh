// DMA system-level scoreboard and functional coverage (cg_dma) for soc_top.
//
// Connects the passive dma_axi_agt, both L2 bank monitors (filtered to DATA_MST_DMA), the DMA
// AXI4-Lite register port and the core AXI4 bridge monitor:
//   - Verifies every DMA AXI4 burst reaches the L2 bank selected by its address unchanged (kind,
//     addr, len, size, burst, data, strb), or receives DECERR without reaching either L2 bank when
//     addressed outside L2 (DMA-03, DMA-05, BUS-01, BUS-04).
//   - Tracks per-channel 3D configuration, BUSY write-protection attempts, SLVERR, 4 KiB boundary
//     splits, simultaneous active channels, error/completion outcomes with IRQ_EN, and real-time
//     Core x DMA bank concurrency.
//   - Samples cg_dma (Table 6 of docs/verif/verification-plan.md).
`uvm_analysis_imp_decl(_dma_reg)
`uvm_analysis_imp_decl(_dma_axi)
`uvm_analysis_imp_decl(_dma_l2_0)
`uvm_analysis_imp_decl(_dma_l2_1)
`uvm_analysis_imp_decl(_dma_core_axi)

typedef enum int {
  DmaSimulSingle = 0,
  DmaSimulDualRd = 1,
  DmaSimulRdWr   = 2,
  DmaSimulAll3   = 3
} top_dma_simul_e;

typedef enum int {
  DmaOverlapNone     = 0,
  DmaOverlapDiffBank = 1,
  DmaOverlapSameBank = 2
} top_dma_overlap_e;

class top_dma_scoreboard extends uvm_component;

  uvm_analysis_imp_dma_reg #(axil_item, top_dma_scoreboard)     dma_reg_export;
  uvm_analysis_imp_dma_axi #(axi_item, top_dma_scoreboard)      dma_axi_export;
  uvm_analysis_imp_dma_l2_0 #(axi_item, top_dma_scoreboard)     l2_0_export;
  uvm_analysis_imp_dma_l2_1 #(axi_item, top_dma_scoreboard)     l2_1_export;
  uvm_analysis_imp_dma_core_axi #(axi_item, top_dma_scoreboard) core_axi_export;

  top_env_cfg cfg;

  // Pairing queues indexed by {bank[0], is_write[0], mst_id[1:0]} (0..15).
  axi_item dma_q[16][$];
  axi_item l2_q[16][$];

  // Recent core AXI accesses for temporal overlap detection against DMA bursts.
  typedef struct {
    time start_t;
    time end_t;
    bit  bank;
  } core_win_t;
  core_win_t core_wins[$];

  // Mirrored per-channel DMA configuration registers.
  bit [31:0] ch_addr[3];
  bit [31:0] ch_len[3];
  bit [31:0] ch_cnt1[3];
  bit [31:0] ch_stride1[3];
  bit [31:0] ch_cnt2[3];
  bit [31:0] ch_stride2[3];
  bit        ch_irq_en[3];
  bit        ch_started[3];
  bit        ch_saw_err[3];
  bit [2:0]  wr_busy_q[$];
  bit [31:0] last_end_addr[3];
  bit        last_hit_4k[3];

  // Counters
  int unsigned dma_bursts, dma_decerrs, l2_matched, overlap_same, overlap_diff;
  int unsigned busy_wr_attempts, reg_slverrs, splits_4k;

  // Coverage sample variables
  int unsigned      cov_ch;
  bit [31:0]        cov_len, cov_cnt1, cov_cnt2, cov_stride1, cov_stride2;
  bit               cov_irq_en, cov_crosses_4k;
  top_dma_simul_e   cov_simul;

  int unsigned      cov_axi_ch;
  bit [7:0]         cov_burst_len;
  bit               cov_axi_err, cov_4k_split;
  top_dma_overlap_e cov_overlap;

  bit               cov_busy_wr;
  bit               cov_slv_we;
  bit               cov_outcome_err;   // 0 = DONE, 1 = ERR
  bit               cov_outcome_irq_en;
  int unsigned      cov_outcome_ch;

  covergroup cg_dma_cfg;
    option.per_instance = 1;
    cp_ch:      coverpoint cov_ch { bins ch0_a = {0}; bins ch1_b = {1}; bins ch2_c = {2}; }
    cp_cnt1:    coverpoint cov_cnt1 { bins zero = {0}; bins one = {1}; bins small_ = {[2:4]}; bins large_ = {[5:$]}; }
    cp_cnt2:    coverpoint cov_cnt2 { bins zero = {0}; bins one = {1}; bins small_ = {[2:4]}; bins large_ = {[5:$]}; }
    cp_stride1: coverpoint cov_stride1 { bins zero = {0}; bins nonzero = {[1:$]}; }
    cp_stride2: coverpoint cov_stride2 { bins zero = {0}; bins nonzero = {[1:$]}; }
    cp_len:     coverpoint cov_len {
      bins zero   = {0};
      bins small_ = {[1:64]};
      bins med    = {[65:256]};
      bins large_ = {[257:1024]};
      bins xlarge = {[1025:$]};
    }
    cp_4k:     coverpoint cov_crosses_4k;
    cp_simul:  coverpoint cov_simul;
    cp_irq_en: coverpoint cov_irq_en;
    x_ch_irq:  cross cp_ch, cp_irq_en;
  endgroup

  covergroup cg_dma_axi;
    option.per_instance = 1;
    cp_ch:         coverpoint cov_axi_ch { bins ch0_a = {0}; bins ch1_b = {1}; bins ch2_c = {2}; }
    cp_burst_len:  coverpoint cov_burst_len {
      bins single = {0};
      bins short_ = {[1:7]};
      bins mid    = {[8:14]};
      bins max16  = {15};
    }
    cp_err:        coverpoint cov_axi_err { bins okay = {0}; bins decerr = {1}; }
    x_ch_err:      cross cp_ch, cp_err;
    cp_4k_split:   coverpoint cov_4k_split;
    cp_overlap:    coverpoint cov_overlap;
  endgroup

  covergroup cg_dma_ctrl;
    option.per_instance = 1;
    cp_ch:        coverpoint cov_outcome_ch { bins ch0_a = {0}; bins ch1_b = {1}; bins ch2_c = {2}; }
    cp_irq_en:    coverpoint cov_outcome_irq_en;
    cp_outcome:   coverpoint cov_outcome_err { bins done = {0}; bins err = {1}; }
    x_irq_result: cross cp_ch, cp_irq_en, cp_outcome;
  endgroup

  covergroup cg_dma_misc;
    option.per_instance = 1;
    cp_busy_wr: coverpoint cov_busy_wr { bins ignored_while_busy = {1}; }
  endgroup

  covergroup cg_dma_slverr;
    option.per_instance = 1;
    cp_slv_we: coverpoint cov_slv_we { bins rd_slverr = {0}; bins wr_slverr = {1}; }
  endgroup

  `uvm_component_utils(top_dma_scoreboard)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_dma_cfg    = new(); cg_dma_cfg.set_inst_name({get_full_name(), ".cg_dma_cfg"});
    cg_dma_axi    = new(); cg_dma_axi.set_inst_name({get_full_name(), ".cg_dma_axi"});
    cg_dma_ctrl   = new(); cg_dma_ctrl.set_inst_name({get_full_name(), ".cg_dma_ctrl"});
    cg_dma_misc   = new(); cg_dma_misc.set_inst_name({get_full_name(), ".cg_dma_misc"});
    cg_dma_slverr = new(); cg_dma_slverr.set_inst_name({get_full_name(), ".cg_dma_slverr"});
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    dma_reg_export  = new("dma_reg_export", this);
    dma_axi_export  = new("dma_axi_export", this);
    l2_0_export     = new("l2_0_export", this);
    l2_1_export     = new("l2_1_export", this);
    core_axi_export = new("core_axi_export", this);
  endfunction

  function void clear_state();
    foreach (dma_q[i]) dma_q[i].delete();
    foreach (l2_q[i]) l2_q[i].delete();
    core_wins.delete();
    wr_busy_q.delete();
    for (int c = 0; c < 3; c++) begin
      ch_addr[c]       = '0;
      ch_len[c]        = '0;
      ch_cnt1[c]       = '0;
      ch_stride1[c]    = '0;
      ch_cnt2[c]       = '0;
      ch_stride2[c]    = '0;
      ch_irq_en[c]     = 1'b0;
      ch_started[c]    = 1'b0;
      ch_saw_err[c]    = 1'b0;
      last_end_addr[c] = '0;
      last_hit_4k[c]   = 1'b0;
    end
  endfunction

  task run_phase(uvm_phase phase);
    virtual axil_if dma_vif = cfg.periph_cfg[soc_pkg::CTRL_SLV_DMA].vif;
    fork
      // Capture dma_busy on the exact AW/W handshake cycle (wr_fire in dma_regs.sv), before
      // axil_monitor emits the completed write on the subsequent B handshake.
      forever begin
        @(dma_vif.cb);
        if (dma_vif.cb.rst_ni !== 1'b1 || dma_vif.rst_ni !== 1'b1) begin
          wr_busy_q.delete();
        end else if (dma_vif.cb.awvalid && dma_vif.cb.awready) begin
          wr_busy_q.push_back(cfg.tb_vif.cb.dma_busy);
        end
      end
      // Clear queues and register mirrors on asynchronous reset.
      forever begin
        @(negedge cfg.tb_vif.rst_n);
        clear_state();
      end
    join
  endtask

  static function bit [31:0] write_masked(bit [31:0] old_v, bit [31:0] wdata, bit [3:0] strb);
    bit [31:0] res = old_v;
    for (int b = 0; b < 4; b++) if (strb[b]) res[8*b +: 8] = wdata[8*b +: 8];
    return res;
  endfunction

  static function int unsigned q_idx(bit bank, bit is_write, bit [1:0] mst_id);
    return {bank, is_write, mst_id};
  endfunction

  static function bit in_l2(bit [31:0] addr);
    return addr >= soc_pkg::L2_BASE && addr < soc_pkg::L2_BASE + soc_pkg::L2_SIZE;
  endfunction

  static function bit l2_bank_of(bit [31:0] addr);
    return (addr >= soc_pkg::L2_BASE + soc_pkg::L2_BANK_SIZE);
  endfunction

  // ---- DMA Register Monitoring ------------------------------------------------------------------

  function void write_dma_reg(axil_item t);
    bit [11:0]   off = {t.addr[11:2], 2'b00};
    int unsigned ch  = off[6:5];
    bit [4:0]    reg_off = off[4:0];
    bit          known = (off[11:7] == 5'd0) && (ch < 3);
    bit [2:0]    busy_at_wr = 3'b000;

    if (t.kind == AxilWrite && wr_busy_q.size() != 0) begin
      busy_at_wr = wr_busy_q.pop_front();
    end

    if (t.resp != 2'b00) begin
      reg_slverrs++;
      if (known) begin
        `uvm_error("DMA_SCB", $sformatf("DMA returned error resp %0d for valid reg 0x%03h",
                                        t.resp, off))
      end
      if (cfg.has_coverage) begin
        cov_slv_we = (t.kind == AxilWrite);
        cg_dma_slverr.sample();
      end
      return;
    end else if (!known) begin
      `uvm_error("DMA_SCB", $sformatf("DMA returned OKAY for unmapped offset 0x%03h", off))
      return;
    end

    if (t.kind == AxilWrite) begin
      if (reg_off != 5'h1C && busy_at_wr[ch]) begin
        busy_wr_attempts++;
        if (cfg.has_coverage) begin
          cov_busy_wr = 1'b1;
          cg_dma_misc.sample();
        end
        return;
      end
      case (reg_off)
        5'h00: ch_addr[ch]    = write_masked(ch_addr[ch],    t.data, t.strb);
        5'h04: ch_len[ch]     = write_masked(ch_len[ch],     t.data, t.strb);
        5'h08: ch_cnt1[ch]    = write_masked(ch_cnt1[ch],    t.data, t.strb);
        5'h0C: ch_stride1[ch] = write_masked(ch_stride1[ch], t.data, t.strb);
        5'h10: ch_cnt2[ch]    = write_masked(ch_cnt2[ch],    t.data, t.strb);
        5'h14: ch_stride2[ch] = write_masked(ch_stride2[ch], t.data, t.strb);
        5'h18: begin
          if (t.strb[0]) begin
            ch_irq_en[ch] = t.data[1];
            if (t.data[0]) sample_start(ch, busy_at_wr);
          end
        end
        5'h1C: begin
          // W1C of DONE (bit 1) or ERR (bit 2): sample only the real outcome of the completed job.
          if (t.strb[0] && ch_started[ch]) begin
            if (t.data[2] && ch_saw_err[ch]) begin
              if (cfg.has_coverage) begin
                cov_outcome_ch     = ch;
                cov_outcome_irq_en = ch_irq_en[ch];
                cov_outcome_err    = 1'b1;
                cg_dma_ctrl.sample();
              end
              ch_started[ch] = 1'b0;
              ch_saw_err[ch] = 1'b0;
            end else if (t.data[1] && !ch_saw_err[ch]) begin
              if (cfg.has_coverage) begin
                cov_outcome_ch     = ch;
                cov_outcome_irq_en = ch_irq_en[ch];
                cov_outcome_err    = 1'b0;
                cg_dma_ctrl.sample();
              end
              ch_started[ch] = 1'b0;
            end
          end
        end
        default: ;
      endcase
    end
  endfunction

  function void sample_start(int unsigned ch, bit [2:0] busy_at_wr);
    bit [2:0]    active;
    bit [31:0]   row_a;
    bit          cross_4k = 1'b0;
    int unsigned max_chk;

    ch_started[ch]  = 1'b1;
    ch_saw_err[ch]  = 1'b0;
    last_hit_4k[ch] = 1'b0;
    active = busy_at_wr | (3'b1 << ch);

    // Detect if the configured start address + len (or first few rows) crosses a 4 KiB boundary.
    if (ch_len[ch] != 0 && ch_cnt1[ch] != 0 && ch_cnt2[ch] != 0) begin
      max_chk = (ch_cnt1[ch] < 8) ? ch_cnt1[ch] : 8;
      row_a = {ch_addr[ch][31:4], 4'b0000};
      for (int unsigned r = 0; r < max_chk; r++) begin
        if ((longint'(row_a[11:0]) + longint'(ch_len[ch])) > 4096) begin
          cross_4k = 1'b1;
          break;
        end
        row_a += ch_stride1[ch];
      end
    end

    if (!cfg.has_coverage) return;
    cov_ch         = ch;
    cov_len        = ch_len[ch];
    cov_cnt1       = ch_cnt1[ch];
    cov_cnt2       = ch_cnt2[ch];
    cov_stride1    = ch_stride1[ch];
    cov_stride2    = ch_stride2[ch];
    cov_irq_en     = ch_irq_en[ch];
    cov_crosses_4k = cross_4k;

    if (active == 3'b111)                                  cov_simul = DmaSimulAll3;
    else if (active[2] && (active[0] || active[1]))        cov_simul = DmaSimulRdWr;
    else if (active == 3'b011)                             cov_simul = DmaSimulDualRd;
    else                                                   cov_simul = DmaSimulSingle;

    cg_dma_cfg.sample();
  endfunction

  // ---- Core AXI4 Monitoring (for Core x DMA overlap) --------------------------------------------

  function void write_dma_core_axi(axi_item t);
    core_win_t w;
    w.start_t = t.start_time;
    w.end_t   = t.end_time;
    w.bank    = l2_bank_of(t.addr);
    core_wins.push_back(w);
    if (core_wins.size() > 64) void'(core_wins.pop_front());
  endfunction

  function top_dma_overlap_e detect_overlap(axi_item t);
    bit               dma_bank = l2_bank_of(t.addr);
    top_dma_overlap_e best = DmaOverlapNone;
    foreach (core_wins[i]) begin
      if (core_wins[i].end_t >= t.start_time && core_wins[i].start_t <= t.end_time) begin
        if (core_wins[i].bank == dma_bank) return DmaOverlapSameBank;
        best = DmaOverlapDiffBank;
      end
    end
    return best;
  endfunction

  // ---- DMA AXI4 & L2 Bank Routing Checks --------------------------------------------------------

  function void write_dma_axi(axi_item t);
    int unsigned      ch = (t.kind == AxiWrite) ? 2 : int'(t.id[0]);
    bit [31:0]        end_addr = t.addr + ((32'(t.len) + 32'd1) << t.size);
    bit               is_4k_split;
    top_dma_overlap_e ov = DmaOverlapNone;

    dma_bursts++;
    is_4k_split = last_hit_4k[ch] && (t.addr == last_end_addr[ch]) && (t.addr[11:0] == 12'h000);
    if (is_4k_split) splits_4k++;
    last_end_addr[ch] = end_addr;
    last_hit_4k[ch]   = (end_addr[11:0] == 12'h000);

    if (!in_l2(t.addr)) begin
      dma_decerrs++;
      ch_saw_err[ch] = 1'b1;
      if (!t.error()) begin
        `uvm_error("DMA_SCB", $sformatf("DMA access outside L2 (%s) got OKAY instead of DECERR",
                                        t.convert2string()))
      end else begin
        foreach (t.resp[i]) begin
          if (t.resp[i] != 2'b11) begin
            `uvm_error("DMA_SCB", $sformatf("DMA access outside L2 (%s) got resp %0d, expected DECERR (3)",
                                            t.convert2string(), t.resp[i]))
          end
        end
      end
    end else begin
      bit          bank = l2_bank_of(t.addr);
      int unsigned idx  = q_idx(bank, (t.kind == AxiWrite), t.id[1:0]);
      ov = detect_overlap(t);
      if (ov == DmaOverlapSameBank) overlap_same++;
      else if (ov == DmaOverlapDiffBank) overlap_diff++;
      if (t.error()) begin
        `uvm_error("DMA_SCB", $sformatf("DMA access inside L2 (%s) got error response",
                                        t.convert2string()))
      end
      dma_q[idx].push_back(t);
      try_match(idx);
    end

    if (cfg.has_coverage) begin
      cov_axi_ch    = ch;
      cov_burst_len = t.len;
      cov_axi_err   = t.error();
      cov_4k_split  = is_4k_split;
      cov_overlap   = ov;
      cg_dma_axi.sample();
    end
  endfunction

  function void handle_l2(bit bank, axi_item t);
    int unsigned idx;
    // Ignore core-originated transactions: MSB of slave ID selects the master.
    if (t.id[soc_pkg::AXI_ID_MST_W] != soc_pkg::DATA_MST_DMA[0]) return;
    idx = q_idx(bank, (t.kind == AxiWrite), t.id[1:0]);
    l2_q[idx].push_back(t);
    try_match(idx);
  endfunction

  function void write_dma_l2_0(axi_item t);
    handle_l2(1'b0, t);
  endfunction

  function void write_dma_l2_1(axi_item t);
    handle_l2(1'b1, t);
  endfunction

  function void try_match(int unsigned idx);
    while (dma_q[idx].size() != 0 && l2_q[idx].size() != 0) begin
      axi_item d = dma_q[idx].pop_front();
      axi_item s = l2_q[idx].pop_front();
      l2_matched++;
      if (d.kind != s.kind || d.addr != s.addr || d.len != s.len ||
          d.size != s.size || d.burst != s.burst || d.data.size() != s.data.size()) begin
        `uvm_error("DMA_SCB", $sformatf("DMA->L2 header mismatch: DMA %s vs L2 %s",
                                        d.convert2string(), s.convert2string()))
        continue;
      end
      foreach (d.data[i]) begin
        if (d.data[i] !== s.data[i]) begin
          `uvm_error("DMA_SCB", $sformatf("DMA->L2 data mismatch at %s beat %0d: 0x%032h vs 0x%032h",
                                          d.convert2string(), i, d.data[i], s.data[i]))
          break;
        end
        if (d.kind == AxiWrite && d.strb[i] !== s.strb[i]) begin
          `uvm_error("DMA_SCB", $sformatf("DMA->L2 strb mismatch at %s beat %0d: 0x%04h vs 0x%04h",
                                          d.convert2string(), i, d.strb[i], s.strb[i]))
          break;
        end
      end
    end
  endfunction

  function void check_phase(uvm_phase phase);
    int unsigned left_d = 0, left_s = 0;
    foreach (dma_q[i]) left_d += dma_q[i].size();
    foreach (l2_q[i])  left_s += l2_q[i].size();
    if (left_d + left_s != 0) begin
      `uvm_error("DMA_SCB", $sformatf("Unmatched DMA/L2 bursts at end (DMA=%0d, L2=%0d)",
                                      left_d, left_s))
    end
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("DMA_SCB", $sformatf({"DMA bursts %0d (matched %0d, DECERR %0d, 4KiB splits %0d); ",
                                    "Core x DMA overlap same-bank %0d, diff-bank %0d; ",
                                    "busy writes %0d, reg SLVERR %0d"},
                                   dma_bursts, l2_matched, dma_decerrs, splits_4k,
                                   overlap_same, overlap_diff, busy_wr_attempts, reg_slverrs),
              UVM_LOW)
    if (cfg.has_coverage) begin
      `uvm_info("COV", $sformatf("cg_dma_cfg %.1f %%, cg_dma_axi %.1f %%, cg_dma_ctrl %.1f %%",
                                 cg_dma_cfg.get_coverage(), cg_dma_axi.get_coverage(),
                                 cg_dma_ctrl.get_coverage()), UVM_LOW)
    end
  endfunction

endclass
