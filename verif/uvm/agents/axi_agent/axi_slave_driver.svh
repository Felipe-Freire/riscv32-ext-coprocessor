// Active AXI4 128-bit subordinate (memory model) for block-level UVM testbenches (e.g. dma_top).
// Enabled only when axi_agent_cfg.is_active == UVM_ACTIVE; passive environments (soc_top) never
// instantiate it.
//
// Features:
//   - Sparse 128-bit associative memory covering the full 32-bit address space (16-byte word key).
//   - Independent read and write channels; multiple outstanding reads tracked per ARID with
//     optional random beat interleaving between IDs.
//   - Range check: accesses outside [mem_base, mem_base + mem_size) receive DECERR when
//     check_range is enabled and do not mutate memory.
//   - Per-ID programmable SLVERR/DECERR injection on reads (first, middle, last, all or random
//     beat, optionally targeting a specific burst index) and writes (B response).
//   - Randomized backpressure on ARREADY, RVALID, AWREADY, WREADY and BVALID latency, while
//     strictly holding valid payloads stable until their handshake (matching axi_if SVA rules).
//   - Reset-aware: clears in-flight queues and outputs on !rst_ni while retaining memory contents.

class axi_slave_driver extends uvm_component;

  axi_agent_cfg cfg;

  // Sparse 128-bit storage indexed by word address addr[31:4].
  bit [127:0] mem[bit [27:0]];

  // Statistics
  int unsigned n_rd_bursts, n_wr_bursts, n_rd_errs, n_wr_errs, n_interleaves;

  // Per-ID read burst tracking
  typedef struct {
    bit [7:0]    id;
    bit [31:0]   addr;
    bit [7:0]    len;
    bit [2:0]    size;
    bit [1:0]    burst;
    int unsigned beat_idx;
    bit          err_en;
    bit [1:0]    err_resp;
    int          err_beat;      // -1: all beats, >=0: specific beat index
  } rd_req_t;

  // Write channel tracking
  typedef struct {
    bit [7:0]  id;
    bit [31:0] addr;
    bit [7:0]  len;
    bit [2:0]  size;
    bit [1:0]  burst;
    bit        out_of_range;
    bit        err_en;
    bit [1:0]  err_resp;
  } aw_req_t;

  typedef struct {
    bit [127:0] data[$];
    bit [15:0]  strb[$];
  } w_burst_t;

  typedef struct {
    bit [7:0]    id;
    bit [1:0]    resp;
    int unsigned wait_cnt;
  } b_req_t;

  // Per-ID error injection descriptors (IDs 0..3 sufficient for block DMA, extended to 256)
  typedef struct {
    bit            en;
    axi_err_mode_e mode;
    bit [1:0]      resp;
    int            target_burst; // -1: every burst while en==1; >=0: one-shot on burst count
    int unsigned   seen_bursts;
  } rd_err_cfg_t;

  typedef struct {
    bit          en;
    bit [1:0]    resp;
    int          target_burst;   // -1: every burst while en==1; >=0: one-shot on burst count
    int unsigned seen_bursts;
  } wr_err_cfg_t;

  rd_err_cfg_t rd_err_cfg[256];
  wr_err_cfg_t wr_err_cfg;

  protected rd_req_t    rd_q[$];
  protected aw_req_t    aw_q[$];
  protected w_burst_t   wb_q[$];
  protected bit [127:0] w_cur_data[$];
  protected bit [15:0]  w_cur_strb[$];
  protected b_req_t     b_q[$];

  protected bit         r_active;
  protected bit [7:0]   last_r_id;
  protected bit         have_last_r_id;
  protected bit         b_active;

  `uvm_component_utils(axi_slave_driver)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // ---- Memory helpers -------------------------------------------------------------------------

  function void mem_clear();
    mem.delete();
  endfunction

  function void write_word128(bit [31:0] addr, bit [127:0] val);
    mem[addr[31:4]] = val;
  endfunction

  function bit [127:0] read_word128(bit [31:0] addr);
    if (mem.exists(addr[31:4])) return mem[addr[31:4]];
    return 128'h0;
  endfunction

  function bit addr_in_range(bit [31:0] addr, bit [7:0] len, bit [2:0] size);
    longint unsigned start_a, end_a, win_lo, win_hi;
    if (!cfg.check_range) return 1'b1;
    start_a = longint'(addr);
    end_a   = start_a + (longint'(len + 1) << size);
    win_lo  = longint'(cfg.mem_base);
    win_hi  = win_lo + longint'(cfg.mem_size);
    return (start_a >= win_lo) && (end_a <= win_hi);
  endfunction

  // ---- Error injection helpers ----------------------------------------------------------------

  function void clear_err_injection();
    foreach (rd_err_cfg[i]) begin
      rd_err_cfg[i].en           = 1'b0;
      rd_err_cfg[i].mode         = AxiErrNone;
      rd_err_cfg[i].resp         = 2'b00;
      rd_err_cfg[i].target_burst = -1;
      rd_err_cfg[i].seen_bursts  = 0;
    end
    wr_err_cfg.en           = 1'b0;
    wr_err_cfg.resp         = 2'b00;
    wr_err_cfg.target_burst = -1;
    wr_err_cfg.seen_bursts  = 0;
  endfunction

  function void set_rd_err(bit [7:0] id, axi_err_mode_e mode, bit [1:0] resp = 2'b10,
                           int target_burst = -1);
    rd_err_cfg[id].en           = (mode != AxiErrNone);
    rd_err_cfg[id].mode         = mode;
    rd_err_cfg[id].resp         = resp;
    rd_err_cfg[id].target_burst = target_burst;
    rd_err_cfg[id].seen_bursts  = 0;
  endfunction

  function void set_wr_err(bit en, bit [1:0] resp = 2'b10, int target_burst = -1);
    wr_err_cfg.en           = en;
    wr_err_cfg.resp         = resp;
    wr_err_cfg.target_burst = target_burst;
    wr_err_cfg.seen_bursts  = 0;
  endfunction

  // ---- Internal helpers -----------------------------------------------------------------------

  protected function void drive_idle();
    cfg.vif.ar_ready <= 1'b0;
    cfg.vif.r_valid  <= 1'b0;
    cfg.vif.r_id     <= '0;
    cfg.vif.r_data   <= '0;
    cfg.vif.r_resp   <= 2'b00;
    cfg.vif.r_last   <= 1'b0;
    cfg.vif.aw_ready <= 1'b0;
    cfg.vif.w_ready  <= 1'b0;
    cfg.vif.b_valid  <= 1'b0;
    cfg.vif.b_id     <= '0;
    cfg.vif.b_resp   <= 2'b00;
  endfunction

  protected function void clear_queues();
    rd_q.delete();
    aw_q.delete();
    wb_q.delete();
    w_cur_data.delete();
    w_cur_strb.delete();
    b_q.delete();
    r_active       = 1'b0;
    b_active       = 1'b0;
    have_last_r_id = 1'b0;
  endfunction

  protected function bit [31:0] calc_beat_addr(bit [31:0] base, bit [7:0] len, bit [2:0] size,
                                               bit [1:0] burst, int unsigned i);
    bit [31:0] aligned = base & ~((32'd1 << size) - 1);
    bit [31:0] bytes   = (32'd1 << size) * (len + 1);
    bit [31:0] a;
    if (i == 0 || burst == 2'b00) return base;
    a = aligned + i * (32'd1 << size);
    if (burst == 2'b10) a = (base & ~(bytes - 1)) | (a & (bytes - 1));
    return a;
  endfunction

  protected function int pick_err_beat(axi_err_mode_e mode, bit [7:0] len);
    case (mode)
      AxiErrFirstBeat: return 0;
      AxiErrMidBeat:   return int'(len) / 2;
      AxiErrLastBeat:  return int'(len);
      AxiErrRandBeat:  return $urandom_range(int'(len), 0);
      default:         return -1; // all beats
    endcase
  endfunction

  protected function void pair_writes();
    while (aw_q.size() > 0 && wb_q.size() > 0) begin
      aw_req_t  aw = aw_q.pop_front();
      w_burst_t wb = wb_q.pop_front();
      b_req_t   br;
      br.id = aw.id;
      if (aw.out_of_range) begin
        br.resp = 2'b11; // DECERR
        n_wr_errs++;
      end else if (aw.err_en) begin
        br.resp = aw.err_resp;
        n_wr_errs++;
      end else begin
        br.resp = 2'b00; // OKAY
        foreach (wb.data[i]) begin
          bit [31:0]  ba  = calc_beat_addr(aw.addr, aw.len, aw.size, aw.burst, i);
          bit [127:0] cur = read_word128(ba);
          for (int b = 0; b < 16; b++) begin
            if (wb.strb[i][b]) cur[8*b +: 8] = wb.data[i][8*b +: 8];
          end
          write_word128(ba, cur);
        end
      end
      if (cfg.b_delay_max > cfg.b_delay_min) begin
        br.wait_cnt = $urandom_range(cfg.b_delay_max, cfg.b_delay_min);
      end else begin
        br.wait_cnt = cfg.b_delay_min;
      end
      b_q.push_back(br);
      n_wr_bursts++;
    end
  endfunction

  protected function int select_rd_idx();
    int eligible[$];
    bit seen_id[bit [7:0]];
    if (rd_q.size() == 0) return -1;
    // Per AXI4 ordering, only the oldest outstanding read of each ARID may emit a beat.
    foreach (rd_q[i]) begin
      if (!seen_id.exists(rd_q[i].id)) begin
        seen_id[rd_q[i].id] = 1'b1;
        eligible.push_back(i);
      end
    end
    if (!cfg.r_interleave || eligible.size() == 1) return eligible[0];
    return eligible[$urandom_range(eligible.size() - 1, 0)];
  endfunction

  // ---- Main loop ------------------------------------------------------------------------------

  task run_phase(uvm_phase phase);
    int unsigned ar_stall = 0;
    int unsigned aw_stall = 0;
    int unsigned w_stall  = 0;
    int          cur_r_idx = -1;

    clear_err_injection();
    clear_queues();
    drive_idle();

    forever begin
      @(cfg.vif.cb);
      if (cfg.vif.cb.rst_ni !== 1'b1 || cfg.vif.rst_ni !== 1'b1) begin
        clear_queues();
        drive_idle();
        ar_stall  = 0;
        aw_stall  = 0;
        w_stall   = 0;
        cur_r_idx = -1;
        continue;
      end

      // 1. Sample completed handshakes from the edge that just elapsed
      if (cfg.vif.cb.ar_valid && cfg.vif.cb.ar_ready) begin
        rd_req_t rq;
        bit [7:0] id = cfg.vif.cb.ar_id;
        rq.id       = id;
        rq.addr     = cfg.vif.cb.ar_addr;
        rq.len      = cfg.vif.cb.ar_len;
        rq.size     = cfg.vif.cb.ar_size;
        rq.burst    = cfg.vif.cb.ar_burst;
        rq.beat_idx = 0;
        rq.err_en   = 1'b0;
        rq.err_resp = 2'b00;
        rq.err_beat = -1;
        if (!addr_in_range(rq.addr, rq.len, rq.size)) begin
          rq.err_en   = 1'b1;
          rq.err_resp = 2'b11; // DECERR
          rq.err_beat = -1;
          n_rd_errs++;
        end else if (rd_err_cfg[id].en) begin
          if (rd_err_cfg[id].target_burst < 0 ||
              int'(rd_err_cfg[id].seen_bursts) == rd_err_cfg[id].target_burst) begin
            rq.err_en   = 1'b1;
            rq.err_resp = rd_err_cfg[id].resp;
            rq.err_beat = pick_err_beat(rd_err_cfg[id].mode, rq.len);
            n_rd_errs++;
            if (rd_err_cfg[id].target_burst >= 0) rd_err_cfg[id].en = 1'b0;
          end
          rd_err_cfg[id].seen_bursts++;
        end
        rd_q.push_back(rq);
        n_rd_bursts++;
      end

      if (cfg.vif.cb.r_valid && cfg.vif.cb.r_ready) begin
        r_active = 1'b0;
        if (cur_r_idx >= 0 && cur_r_idx < rd_q.size()) begin
          if (have_last_r_id && rd_q[cur_r_idx].id != last_r_id) n_interleaves++;
          last_r_id      = rd_q[cur_r_idx].id;
          have_last_r_id = 1'b1;
          if (rd_q[cur_r_idx].beat_idx == rd_q[cur_r_idx].len) begin
            rd_q.delete(cur_r_idx);
          end else begin
            rd_q[cur_r_idx].beat_idx++;
          end
        end
        cur_r_idx = -1;
      end

      if (cfg.vif.cb.aw_valid && cfg.vif.cb.aw_ready) begin
        aw_req_t aw;
        aw.id           = cfg.vif.cb.aw_id;
        aw.addr         = cfg.vif.cb.aw_addr;
        aw.len          = cfg.vif.cb.aw_len;
        aw.size         = cfg.vif.cb.aw_size;
        aw.burst        = cfg.vif.cb.aw_burst;
        aw.out_of_range = !addr_in_range(aw.addr, aw.len, aw.size);
        aw.err_en       = 1'b0;
        aw.err_resp     = 2'b00;
        if (!aw.out_of_range && wr_err_cfg.en) begin
          if (wr_err_cfg.target_burst < 0 ||
              int'(wr_err_cfg.seen_bursts) == wr_err_cfg.target_burst) begin
            aw.err_en   = 1'b1;
            aw.err_resp = wr_err_cfg.resp;
            if (wr_err_cfg.target_burst >= 0) wr_err_cfg.en = 1'b0;
          end
          wr_err_cfg.seen_bursts++;
        end
        aw_q.push_back(aw);
      end

      if (cfg.vif.cb.w_valid && cfg.vif.cb.w_ready) begin
        w_cur_data.push_back(cfg.vif.cb.w_data);
        w_cur_strb.push_back(cfg.vif.cb.w_strb);
        if (cfg.vif.cb.w_last) begin
          w_burst_t wb;
          wb.data = w_cur_data;
          wb.strb = w_cur_strb;
          wb_q.push_back(wb);
          w_cur_data.delete();
          w_cur_strb.delete();
        end
      end

      pair_writes();

      if (cfg.vif.cb.b_valid && cfg.vif.cb.b_ready) begin
        b_active = 1'b0;
        if (b_q.size() > 0) void'(b_q.pop_front());
      end

      // 2. Drive next-cycle ready signals
      if (rd_q.size() >= cfg.max_outstanding_rd) begin
        cfg.vif.ar_ready <= 1'b0;
      end else if (ar_stall > 0) begin
        cfg.vif.ar_ready <= 1'b0;
        ar_stall--;
      end else if (cfg.ar_stall_pct > 0 && $urandom_range(99) < cfg.ar_stall_pct) begin
        cfg.vif.ar_ready <= 1'b0;
        ar_stall = $urandom_range(cfg.ar_stall_max > 1 ? cfg.ar_stall_max - 1 : 0);
      end else begin
        int unsigned roll = $urandom_range(99, 0);
        cfg.vif.ar_ready <= (roll < cfg.ar_ready_pct);
      end

      if (aw_q.size() >= cfg.max_outstanding_wr) begin
        cfg.vif.aw_ready <= 1'b0;
      end else if (aw_stall > 0) begin
        cfg.vif.aw_ready <= 1'b0;
        aw_stall--;
      end else begin
        int unsigned roll = $urandom_range(99, 0);
        cfg.vif.aw_ready <= (roll < cfg.aw_ready_pct);
      end

      if (w_stall > 0) begin
        cfg.vif.w_ready <= 1'b0;
        w_stall--;
      end else begin
        int unsigned roll = $urandom_range(99, 0);
        cfg.vif.w_ready <= (roll < cfg.w_ready_pct);
      end

      // 3. Drive R channel (hold payload unchanged while r_active)
      if (!r_active) begin
        int idx = select_rd_idx();
        if (idx >= 0 && $urandom_range(99) < cfg.r_valid_pct) begin
          rd_req_t    rq     = rd_q[idx];
          bit [31:0]  ba     = calc_beat_addr(rq.addr, rq.len, rq.size, rq.burst, rq.beat_idx);
          bit         do_err = rq.err_en && (rq.err_beat < 0 || int'(rq.beat_idx) == rq.err_beat);
          cfg.vif.r_valid <= 1'b1;
          cfg.vif.r_id    <= rq.id;
          cfg.vif.r_data  <= do_err ? 128'hDEAD_BEEF_DEAD_BEEF_DEAD_BEEF_DEAD_BEEF
                                    : read_word128(ba);
          cfg.vif.r_resp  <= do_err ? rq.err_resp : 2'b00;
          cfg.vif.r_last  <= (rq.beat_idx == rq.len);
          r_active         = 1'b1;
          cur_r_idx        = idx;
        end else begin
          cfg.vif.r_valid <= 1'b0;
        end
      end

      // 4. Drive B channel (hold payload unchanged while b_active)
      if (!b_active) begin
        if (b_q.size() > 0) begin
          if (b_q[0].wait_cnt == 0) begin
            cfg.vif.b_valid <= 1'b1;
            cfg.vif.b_id    <= b_q[0].id;
            cfg.vif.b_resp  <= b_q[0].resp;
            b_active         = 1'b1;
          end else begin
            b_q[0].wait_cnt--;
            cfg.vif.b_valid <= 1'b0;
          end
        end else begin
          cfg.vif.b_valid <= 1'b0;
        end
      end
    end
  endtask

  function void report_phase(uvm_phase phase);
    `uvm_info("AXI_SLV", $sformatf("%0d read bursts (%0d err, %0d ID switches), %0d write bursts (%0d err)",
                                   n_rd_bursts, n_rd_errs, n_interleaves, n_wr_bursts, n_wr_errs),
              UVM_LOW)
  endfunction

endclass
