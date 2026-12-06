// Base virtual sequence with register, memory, stream and polling helpers for dma_top.
class dma_base_vseq extends uvm_sequence #(uvm_sequence_item);

  `uvm_object_utils(dma_base_vseq)
  `uvm_declare_p_sequencer(dma_vseqr)

  function new(string name = "dma_base_vseq");
    super.new(name);
  endfunction

  static function bit [31:0] ch_addr(int unsigned ch, bit [4:0] off);
    return (32'(ch) << 5) | 32'(off);
  endfunction

  task automatic reg_wr(bit [31:0] addr, bit [31:0] data, bit [3:0] strb = 4'hF,
                        output bit [1:0] resp);
    axil_write_seq seq = axil_write_seq::type_id::create("wr");
    seq.addr = addr;
    seq.data = data;
    seq.strb = strb;
    seq.start(p_sequencer.axil_sqr);
    resp = seq.resp;
  endtask

  task automatic reg_wr_ok(bit [31:0] addr, bit [31:0] data, bit [3:0] strb = 4'hF);
    bit [1:0] resp;
    reg_wr(addr, data, strb, resp);
  endtask

  task automatic reg_rd(bit [31:0] addr, output bit [31:0] data, output bit [1:0] resp);
    axil_read_seq seq = axil_read_seq::type_id::create("rd");
    seq.addr = addr;
    seq.start(p_sequencer.axil_sqr);
    data = seq.data;
    resp = seq.resp;
  endtask

  task automatic reg_rd_ok(bit [31:0] addr, output bit [31:0] data);
    bit [1:0] resp;
    reg_rd(addr, data, resp);
  endtask

  task automatic cfg_ch(int unsigned ch, bit [31:0] addr, bit [31:0] len,
                        bit [31:0] cnt1 = 1, bit [31:0] stride1 = 0,
                        bit [31:0] cnt2 = 1, bit [31:0] stride2 = 0);
    reg_wr_ok(ch_addr(ch, 5'h00), addr);
    reg_wr_ok(ch_addr(ch, 5'h04), len);
    reg_wr_ok(ch_addr(ch, 5'h08), cnt1);
    reg_wr_ok(ch_addr(ch, 5'h0C), stride1);
    reg_wr_ok(ch_addr(ch, 5'h10), cnt2);
    reg_wr_ok(ch_addr(ch, 5'h14), stride2);
  endtask

  task automatic cfg_job(dma_job j);
    cfg_ch(j.ch, j.addr, j.len, j.cnt1, j.stride1, j.cnt2, j.stride2);
  endtask

  task automatic start_ch(int unsigned ch, bit irq_en = 1'b0);
    reg_wr_ok(ch_addr(ch, 5'h18), {30'd0, irq_en, 1'b1});
  endtask

  task automatic clear_ch(int unsigned ch, bit [1:0] mask = 2'b11);
    reg_wr_ok(ch_addr(ch, 5'h1C), {29'd0, mask, 1'b0});
  endtask

  task automatic wait_ch_end(int unsigned ch, output bit [31:0] status,
                             input int unsigned max_polls = 20000);
    bit [1:0] resp;
    status = 32'h0;
    for (int unsigned i = 0; i < max_polls; i++) begin
      reg_rd(ch_addr(ch, 5'h1C), status, resp);
      if (resp == 2'b11 || p_sequencer.cfg.tb_vif.rst_n !== 1'b1) begin
        status = 32'h0;
        return;
      end
      if (status[1] || status[2]) return;
      p_sequencer.cfg.tb_vif.wait_cycles(1);
    end
    `uvm_error("DMA_SEQ", $sformatf(
      "ch%0d timed out waiting for DONE/ERR (status=0x%08h busy=%3b rd_a=%0d rd_b=%0d wr_c=%0d fifo=[%0d,%0d,%0d] addr_st=%3b)",
      ch, status, p_sequencer.cfg.tb_vif.cb.dma_busy,
      p_sequencer.cfg.tb_vif.cb.rd_a_state, p_sequencer.cfg.tb_vif.cb.rd_b_state,
      p_sequencer.cfg.tb_vif.cb.wr_c_state,
      p_sequencer.cfg.tb_vif.cb.rd_a_fifo_cnt, p_sequencer.cfg.tb_vif.cb.rd_b_fifo_cnt,
      p_sequencer.cfg.tb_vif.cb.wr_c_fifo_cnt, p_sequencer.cfg.tb_vif.cb.addr_state))
  endtask

  function automatic bit [127:0] make_word128(bit [31:0] tag, int unsigned idx);
    bit [31:0] w0 = tag ^ (idx * 32'h9E37_79B1) ^ 32'hA5A5_0001;
    bit [31:0] w1 = {w0[15:0], w0[31:16]} ^ 32'h5A5A_1234;
    bit [31:0] w2 = (tag + idx) * 32'h0101_0101 ^ 32'hC3C3_5678;
    bit [31:0] w3 = ~(w0 ^ w2) ^ 32'h3C3C_9ABC;
    return {w3, w2, w1, w0};
  endfunction

  function void fill_l2_range(bit [31:0] base, int unsigned n_words, bit [31:0] tag);
    for (int unsigned i = 0; i < n_words; i++) begin
      p_sequencer.axi_slv.write_word128(base + (i << 4), make_word128(tag, i));
    end
  endfunction

  function void fill_l2_for_job(bit [31:0] addr, bit [31:0] len, bit [31:0] cnt1,
                                bit [31:0] stride1, bit [31:0] cnt2, bit [31:0] stride2,
                                bit [31:0] tag);
    dma_exp_burst_t bursts[$];
    bit             any_4k;
    int unsigned    widx = 0;
    dma_job::predict_bursts(addr, len, cnt1, stride1, cnt2, stride2, bursts, any_4k);
    foreach (bursts[b]) begin
      for (int unsigned i = 0; i <= bursts[b].len; i++) begin
        p_sequencer.axi_slv.write_word128(bursts[b].addr + (i << 4), make_word128(tag, widx));
        widx++;
      end
    end
  endfunction

  function void gen_c_beats(int unsigned n_beats, bit [31:0] tag,
                            output bit [AXIS_MAX_DW-1:0] beats[$]);
    beats.delete();
    for (int unsigned i = 0; i < n_beats; i++) begin
      beats.push_back(AXIS_MAX_DW'(make_word128(tag, i)));
    end
  endfunction

  task automatic send_c_beats(const ref bit [AXIS_MAX_DW-1:0] beats[$],
                              input int unsigned gap_pct = 0, input int unsigned max_gap = 4);
    axis_beats_seq seq = axis_beats_seq::type_id::create("c_beats");
    seq.beats   = beats;
    seq.gap_pct = gap_pct;
    seq.max_gap = max_gap;
    seq.start(p_sequencer.c_sqr);
  endtask

  // End-to-end check that slave memory received the exact C stream beats at predicted addresses.
  function void verify_l2_written(bit [31:0] addr, bit [31:0] len, bit [31:0] cnt1,
                                  bit [31:0] stride1, bit [31:0] cnt2, bit [31:0] stride2,
                                  const ref bit [AXIS_MAX_DW-1:0] sent[$]);
    dma_exp_burst_t bursts[$];
    bit             any_4k;
    int unsigned    idx = 0;
    bit [127:0]     exp_map[bit [27:0]];

    // Fold overwrites (e.g. stride1 == 0 or overlapping stride1 < len) in exact issue order.
    dma_job::predict_bursts(addr, len, cnt1, stride1, cnt2, stride2, bursts, any_4k);
    foreach (bursts[b]) begin
      for (int unsigned i = 0; i <= bursts[b].len; i++) begin
        bit [31:0] a = bursts[b].addr + (i << 4);
        if (idx < sent.size()) begin
          exp_map[a[31:4]] = sent[idx][127:0];
        end
        idx++;
      end
    end
    foreach (exp_map[wa]) begin
      bit [127:0] got = p_sequencer.axi_slv.read_word128({wa, 4'b0000});
      if (got !== exp_map[wa]) begin
        `uvm_error("DMA_SEQ", $sformatf(
          "L2 memory mismatch at 0x%08h: got 0x%032h, expected 0x%032h",
          {wa, 4'b0000}, got, exp_map[wa]))
      end
    end
  endfunction

  function void set_fast_bus();
    p_sequencer.cfg.axi_cfg.ar_ready_pct = 100;
    p_sequencer.cfg.axi_cfg.ar_stall_pct = 0;
    p_sequencer.cfg.axi_cfg.r_valid_pct  = 100;
    p_sequencer.cfg.axi_cfg.r_interleave = 1'b0;
    p_sequencer.cfg.axi_cfg.aw_ready_pct = 100;
    p_sequencer.cfg.axi_cfg.w_ready_pct  = 100;
    p_sequencer.cfg.axi_cfg.b_delay_min  = 0;
    p_sequencer.cfg.axi_cfg.b_delay_max  = 0;
    p_sequencer.cfg.a_cfg.ready_pct      = 100;
    p_sequencer.cfg.a_cfg.stall_pct      = 0;
    p_sequencer.cfg.b_cfg.ready_pct      = 100;
    p_sequencer.cfg.b_cfg.stall_pct      = 0;
  endfunction

  // Runs a single-channel OKAY job end to end (incl. L2 setup, C stream driving and check).
  task automatic run_single_job(int unsigned ch, bit [31:0] addr, bit [31:0] len,
                                bit [31:0] cnt1, bit [31:0] stride1,
                                bit [31:0] cnt2, bit [31:0] stride2,
                                bit irq_en = 1'b0, bit [31:0] tag = 32'h1000,
                                int unsigned c_gap_pct = 0, int unsigned c_max_gap = 4,
                                bit check_mem = 1'b1, bit do_clear = 1'b1);
    bit [31:0]            st;
    bit [AXIS_MAX_DW-1:0] c_beats[$];
    int unsigned          n_c = 0;

    if (ch < 2) begin
      fill_l2_for_job(addr, len, cnt1, stride1, cnt2, stride2, tag);
    end else if (len != 0 && cnt1 != 0 && cnt2 != 0) begin
      n_c = dma_job::row_beats128_of(len) * cnt1 * cnt2;
      gen_c_beats(n_c, tag, c_beats);
    end

    cfg_ch(ch, addr, len, cnt1, stride1, cnt2, stride2);
    start_ch(ch, irq_en);

    if (ch == 2 && n_c > 0) begin
      fork
        send_c_beats(c_beats, c_gap_pct, c_max_gap);
        wait_ch_end(ch, st);
      join
    end else begin
      wait_ch_end(ch, st);
    end

    if (st !== 32'h2) begin
      `uvm_error("DMA_SEQ", $sformatf(
        "ch%0d expected STATUS=0x2 (DONE,!BUSY,!ERR), got 0x%08h (addr=0x%08h len=%0d cnt1=%0d cnt2=%0d)",
        ch, st, addr, len, cnt1, cnt2))
    end
    if (ch == 2 && n_c > 0 && check_mem) begin
      verify_l2_written(addr, len, cnt1, stride1, cnt2, stride2, c_beats);
    end
    if (do_clear) clear_ch(ch, 2'b11);
  endtask

endclass
