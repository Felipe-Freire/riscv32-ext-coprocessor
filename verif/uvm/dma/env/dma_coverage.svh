// Block-level functional coverage collector for dma_top (Table 6 of verification-plan.md).
// Covers registers, WSTRB, SLVERR, BUSY protection, W1C/START interactions, 3D descriptors,
// AXI4 burst lengths / 4 KiB splits / error positions / AR arbitration / R interleaving,
// stream backpressure / gaps / FIFO occupancy / odd-row unpacking, interrupts and lifecycle.

class dma_coverage extends uvm_component;

  dma_env_cfg cfg;

  // ---- Sample variables ----
  // cg_dma_regs
  int unsigned cov_reg_ch;
  bit [4:0]    cov_reg_off;
  bit          cov_reg_we;
  bit [3:0]    cov_reg_strb;
  bit          cov_reg_unaligned;
  // cg_dma_slverr
  bit          cov_slv_we;
  bit          cov_slv_ch3;     // 1: ch==3 (0x60..0x7C), 0: upper window (>=0x80)
  // cg_dma_busy_wr
  int unsigned cov_busy_ch;
  bit [4:0]    cov_busy_off;
  bit          cov_busy_start;
  // cg_dma_w1c
  bit          cov_is_w1c;
  bit [1:0]    cov_w1c_mask;    // {err_bit, done_bit} written to STATUS
  bit          cov_w1c_sim_done;
  bit          cov_w1c_sim_err;
  bit          cov_start_clr_done;
  bit          cov_start_clr_err;

  // cg_dma_cfg
  int unsigned cov_cfg_ch;
  bit [31:0]   cov_len, cov_cnt1, cov_cnt2, cov_stride1, cov_stride2;
  bit          cov_odd8;
  bit          cov_addr_unaligned;
  bit          cov_crosses_4k;
  bit          cov_irq_en;
  dma_simul_e  cov_simul;
  int unsigned cov_s1_rel;      // 0: zero, 1: ==len, 2: >len, 3: 0<s1<len

  // cg_dma_axi
  int unsigned cov_axi_ch;
  bit [7:0]    cov_burst_len;
  bit [1:0]    cov_axi_resp;
  bit          cov_4k_split;
  int unsigned cov_4k_rem;
  int unsigned cov_rd_err_pos;  // 0: single, 1: first, 2: mid, 3: last, 4: all_multi
  // cg_dma_arb
  bit          cov_arb_prio;
  bit          cov_arb_locked;
  bit          cov_r_interleaved;

  // cg_dma_stream
  int unsigned cov_ab_stall;
  int unsigned cov_ab_ch;
  int unsigned cov_c_gap;
  int unsigned cov_c_stall;
  // cg_dma_fifo (sampled from RTL internal wires when !gls)
  int unsigned cov_fifo_ch;
  int unsigned cov_fifo_occ;    // 0: empty, 1: partial, 2: full
  bit [1:0]    cov_fifo_op;     // {push, pop}
  bit          cov_odd_pop;

  // cg_dma_irq_ctrl
  int unsigned cov_out_ch;
  bit          cov_out_irq_en;
  bit          cov_out_err;     // 0: DONE, 1: ERR
  bit          cov_irq_multi;   // >=2 channels asserting enabled IRQ at once
  int unsigned cov_irq_toggle;  // 1: enable while latched (0->1), 2: disable while latched (1->0)

  // cg_dma_lifecycle
  bit          cov_is_b2b;
  bit          cov_is_recov;
  int unsigned cov_b2b_ch;
  int unsigned cov_recov_ch;
  bit          cov_recov_decerr;
  int unsigned cov_rst_rd_state;
  int unsigned cov_rst_wr_state;
  bit          cov_rst_addr_run;
  int unsigned cov_matmul_shape; // 0: single, 1: row, 2: col, 3: grid, 4: odd_k

  // ---- Covergroups ----

  covergroup cg_dma_regs;
    option.per_instance = 1;
    cp_ch: coverpoint cov_reg_ch { bins ch0 = {0}; bins ch1 = {1}; bins ch2 = {2}; }
    cp_off: coverpoint cov_reg_off {
      bins addr    = {5'h00};
      bins len     = {5'h04};
      bins cnt1    = {5'h08};
      bins stride1 = {5'h0C};
      bins cnt2    = {5'h10};
      bins stride2 = {5'h14};
      bins ctrl    = {5'h18};
      bins status  = {5'h1C};
    }
    cp_we: coverpoint cov_reg_we { bins read = {0}; bins write = {1}; }
    x_ch_off_we: cross cp_ch, cp_off, cp_we;
    cp_strb: coverpoint cov_reg_strb iff (cov_reg_we) {
      bins zero   = {4'b0000};
      bins b0     = {4'b0001};
      bins b1     = {4'b0010};
      bins b2     = {4'b0100};
      bins b3     = {4'b1000};
      bins h_lo   = {4'b0011};
      bins h_hi   = {4'b1100};
      bins even_b = {4'b0101};
      bins odd_b  = {4'b1010};
      bins lo3    = {4'b0111};
      bins hi3    = {4'b1110};
      bins full   = {4'b1111};
    }
    cp_unaligned: coverpoint cov_reg_unaligned { bins aligned = {0}; bins unaligned = {1}; }
  endgroup

  covergroup cg_dma_slverr;
    option.per_instance = 1;
    cp_we:  coverpoint cov_slv_we  { bins read = {0}; bins write = {1}; }
    cp_loc: coverpoint cov_slv_ch3 { bins upper_win = {0}; bins ch3_slice = {1}; }
    x_slv:  cross cp_we, cp_loc;
  endgroup

  covergroup cg_dma_busy_wr;
    option.per_instance = 1;
    cp_ch: coverpoint cov_busy_ch { bins ch0 = {0}; bins ch1 = {1}; bins ch2 = {2}; }
    cp_off: coverpoint cov_busy_off {
      bins addr    = {5'h00};
      bins len     = {5'h04};
      bins cnt1    = {5'h08};
      bins stride1 = {5'h0C};
      bins cnt2    = {5'h10};
      bins stride2 = {5'h14};
      bins ctrl    = {5'h18};
    }
    x_ch_off: cross cp_ch, cp_off;
    cp_start_while_busy: coverpoint cov_busy_start { bins start_ignored = {1}; }
  endgroup

  covergroup cg_dma_w1c;
    option.per_instance = 1;
    cp_mask: coverpoint cov_w1c_mask iff (cov_is_w1c) {
      bins none = {2'b00};
      bins done = {2'b01};
      bins err  = {2'b10};
      bins both = {2'b11};
    }
    cp_start_clr_done: coverpoint cov_start_clr_done { bins hit = {1}; }
    cp_start_clr_err:  coverpoint cov_start_clr_err  { bins hit = {1}; }
  endgroup

  covergroup cg_dma_w1c_race;
    option.per_instance = 1;
    cp_sim_done: coverpoint cov_w1c_sim_done { bins hit = {1}; }
    cp_sim_err:  coverpoint cov_w1c_sim_err  { bins hit = {1}; }
  endgroup

  covergroup cg_dma_cfg;
    option.per_instance = 1;
    cp_ch:   coverpoint cov_cfg_ch { bins ch0_a = {0}; bins ch1_b = {1}; bins ch2_c = {2}; }
    cp_cnt1: coverpoint cov_cnt1 {
      bins zero   = {0};
      bins one    = {1};
      bins small_ = {[2:4]};
      bins large_ = {[5:$]};
    }
    cp_cnt2: coverpoint cov_cnt2 {
      bins zero   = {0};
      bins one    = {1};
      bins small_ = {[2:4]};
      bins large_ = {[5:$]};
    }
    cp_len: coverpoint cov_len {
      bins zero   = {0};
      bins b8     = {8};
      bins b16    = {16};
      bins small_ = {[17:64]};
      bins med    = {[65:256]};
      bins large_ = {[257:1024]};
      bins xlarge = {[1025:$]};
    }
    cp_odd8: coverpoint cov_odd8 iff (cov_cfg_ch != 2 && cov_len != 0) {
      bins aligned16 = {0};
      bins odd8      = {1};
    }
    cp_stride1: coverpoint cov_s1_rel iff (cov_cnt1 >= 2 && cov_len != 0) {
      bins zero    = {0};
      bins eq_len  = {1};
      bins gt_len  = {2};
      bins lt_len  = {3};
    }
    cp_stride2: coverpoint cov_stride2 iff (cov_cnt2 >= 2 && cov_len != 0) {
      bins zero    = {0};
      bins nonzero = {[1:$]};
    }
    cp_addr_unaligned: coverpoint cov_addr_unaligned iff (cov_len != 0 && cov_cnt1 != 0 && cov_cnt2 != 0) {
      bins aligned   = {0};
      bins unaligned = {1};
    }
    cp_4k:     coverpoint cov_crosses_4k { bins no = {0}; bins yes = {1}; }
    cp_simul:  coverpoint cov_simul;
    cp_irq_en: coverpoint cov_irq_en { bins off = {0}; bins on = {1}; }
    x_ch_irq:  cross cp_ch, cp_irq_en;
    x_ch_4k:   cross cp_ch, cp_4k;
  endgroup

  covergroup cg_dma_axi;
    option.per_instance = 1;
    cp_ch: coverpoint cov_axi_ch { bins ch0_a = {0}; bins ch1_b = {1}; bins ch2_c = {2}; }
    cp_burst_len: coverpoint cov_burst_len {
      bins single = {0};
      bins short_ = {[1:7]};
      bins mid    = {[8:14]};
      bins max16  = {15};
    }
    cp_resp: coverpoint cov_axi_resp {
      bins okay   = {2'b00};
      bins slverr = {2'b10};
      bins decerr = {2'b11};
    }
    cp_4k_split: coverpoint cov_4k_split { bins no = {0}; bins yes = {1}; }
    cp_4k_rem: coverpoint cov_4k_rem iff (cov_4k_split) {
      bins one   = {1};
      bins few   = {[2:7]};
      bins upper = {[8:15]};
    }
    x_ch_resp:  cross cp_ch, cp_resp;
    x_ch_blen:  cross cp_ch, cp_burst_len;
    x_ch_split: cross cp_ch, cp_4k_split;
  endgroup

  covergroup cg_dma_rd_err_pos;
    option.per_instance = 1;
    cp_pos: coverpoint cov_rd_err_pos {
      bins single_beat = {0};
      bins first_beat  = {1};
      bins mid_beat    = {2};
      bins last_beat   = {3};
      bins all_beats   = {4};
    }
  endgroup

  covergroup cg_dma_arb;
    option.per_instance = 1;
    cp_both_prio: coverpoint cov_arb_prio { bins grant_ch0 = {0}; bins grant_ch1 = {1}; }
    cp_locked:    coverpoint cov_arb_locked { bins unlocked = {0}; bins locked_wait = {1}; }
  endgroup

  covergroup cg_dma_r_interleave;
    option.per_instance = 1;
    cp_hit: coverpoint cov_r_interleaved { bins interleaved = {1}; }
  endgroup

  covergroup cg_dma_stream_ab;
    option.per_instance = 1;
    cp_ch: coverpoint cov_ab_ch { bins ch0_a = {0}; bins ch1_b = {1}; }
    cp_stall: coverpoint cov_ab_stall {
      bins none  = {0};
      bins short_ = {[1:3]};
      bins long_ = {[4:$]};
    }
    x_ch_stall: cross cp_ch, cp_stall;
  endgroup

  covergroup cg_dma_stream_c;
    option.per_instance = 1;
    cp_gap: coverpoint cov_c_gap {
      bins none   = {0};
      bins short_ = {[1:3]};
      bins long_  = {[4:$]};
    }
    cp_stall: coverpoint cov_c_stall {
      bins none   = {0};
      bins short_ = {[1:3]};
      bins long_  = {[4:$]};
    }
  endgroup

  covergroup cg_dma_fifo;
    option.per_instance = 1;
    cp_ch:  coverpoint cov_fifo_ch { bins ch0 = {0}; bins ch1 = {1}; bins ch2 = {2}; }
    cp_occ: coverpoint cov_fifo_occ { bins empty = {0}; bins partial = {1}; bins full = {2}; }
    cp_op:  coverpoint cov_fifo_op {
      bins idle    = {2'b00};
      bins pop     = {2'b01};
      bins push    = {2'b10};
      bins pushpop = {2'b11};
    }
    x_ch_occ: cross cp_ch, cp_occ;
    x_ch_op:  cross cp_ch, cp_op;
  endgroup

  covergroup cg_dma_odd_pop;
    option.per_instance = 1;
    cp_ch: coverpoint cov_ab_ch iff (cov_odd_pop) { bins ch0_a = {0}; bins ch1_b = {1}; }
  endgroup

  covergroup cg_dma_irq_ctrl;
    option.per_instance = 1;
    cp_ch:      coverpoint cov_out_ch { bins ch0 = {0}; bins ch1 = {1}; bins ch2 = {2}; }
    cp_irq_en:  coverpoint cov_out_irq_en { bins off = {0}; bins on = {1}; }
    cp_outcome: coverpoint cov_out_err { bins done = {0}; bins err = {1}; }
    x_ctrl:     cross cp_ch, cp_irq_en, cp_outcome;
  endgroup

  covergroup cg_dma_irq_events;
    option.per_instance = 1;
    cp_multi:  coverpoint cov_irq_multi { bins hit = {1}; }
    cp_toggle: coverpoint cov_irq_toggle {
      bins enable_while_pending  = {1};
      bins disable_while_pending = {2};
    }
  endgroup

  covergroup cg_dma_lifecycle;
    option.per_instance = 1;
    cp_b2b:        coverpoint cov_b2b_ch       iff (cov_is_b2b)   { bins ch0 = {0}; bins ch1 = {1}; bins ch2 = {2}; }
    cp_recov:      coverpoint cov_recov_ch     iff (cov_is_recov) { bins ch0 = {0}; bins ch1 = {1}; bins ch2 = {2}; }
    cp_recov_type: coverpoint cov_recov_decerr iff (cov_is_recov) { bins slverr = {0}; bins decerr = {1}; }
    x_recov:       cross cp_recov, cp_recov_type;
  endgroup

  covergroup cg_dma_reset;
    option.per_instance = 1;
    cp_rd_st: coverpoint cov_rst_rd_state {
      bins req_ar = {dma_pkg::RdReqAr};
      bins wait_r = {dma_pkg::RdWaitR};
      bins drain  = {dma_pkg::RdDrain};
    }
    cp_wr_st: coverpoint cov_rst_wr_state {
      bins wait_dat = {dma_pkg::WrWaitDat};
      bins req_aw   = {dma_pkg::WrReqAw};
      bins send_w   = {dma_pkg::WrSendW};
      bins wait_b   = {dma_pkg::WrWaitB};
    }
    cp_addr_run: coverpoint cov_rst_addr_run { bins active = {1}; }
  endgroup

  covergroup cg_dma_matmul;
    option.per_instance = 1;
    cp_shape: coverpoint cov_matmul_shape {
      bins single = {0};
      bins row    = {1};
      bins col    = {2};
      bins grid   = {3};
      bins odd_k  = {4};
    }
  endgroup

  `uvm_component_utils(dma_coverage)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_dma_regs         = new(); cg_dma_regs.set_inst_name({get_full_name(), ".cg_dma_regs"});
    cg_dma_slverr       = new(); cg_dma_slverr.set_inst_name({get_full_name(), ".cg_dma_slverr"});
    cg_dma_busy_wr      = new(); cg_dma_busy_wr.set_inst_name({get_full_name(), ".cg_dma_busy_wr"});
    cg_dma_w1c          = new(); cg_dma_w1c.set_inst_name({get_full_name(), ".cg_dma_w1c"});
    cg_dma_w1c_race     = new(); cg_dma_w1c_race.set_inst_name({get_full_name(), ".cg_dma_w1c_race"});
    cg_dma_cfg          = new(); cg_dma_cfg.set_inst_name({get_full_name(), ".cg_dma_cfg"});
    cg_dma_axi          = new(); cg_dma_axi.set_inst_name({get_full_name(), ".cg_dma_axi"});
    cg_dma_rd_err_pos   = new(); cg_dma_rd_err_pos.set_inst_name({get_full_name(), ".cg_dma_rd_err_pos"});
    cg_dma_arb          = new(); cg_dma_arb.set_inst_name({get_full_name(), ".cg_dma_arb"});
    cg_dma_r_interleave = new(); cg_dma_r_interleave.set_inst_name({get_full_name(), ".cg_dma_r_interleave"});
    cg_dma_stream_ab    = new(); cg_dma_stream_ab.set_inst_name({get_full_name(), ".cg_dma_stream_ab"});
    cg_dma_stream_c     = new(); cg_dma_stream_c.set_inst_name({get_full_name(), ".cg_dma_stream_c"});
    cg_dma_fifo         = new(); cg_dma_fifo.set_inst_name({get_full_name(), ".cg_dma_fifo"});
    cg_dma_odd_pop      = new(); cg_dma_odd_pop.set_inst_name({get_full_name(), ".cg_dma_odd_pop"});
    cg_dma_irq_ctrl     = new(); cg_dma_irq_ctrl.set_inst_name({get_full_name(), ".cg_dma_irq_ctrl"});
    cg_dma_irq_events   = new(); cg_dma_irq_events.set_inst_name({get_full_name(), ".cg_dma_irq_events"});
    cg_dma_lifecycle    = new(); cg_dma_lifecycle.set_inst_name({get_full_name(), ".cg_dma_lifecycle"});
    cg_dma_reset        = new(); cg_dma_reset.set_inst_name({get_full_name(), ".cg_dma_reset"});
    cg_dma_matmul       = new(); cg_dma_matmul.set_inst_name({get_full_name(), ".cg_dma_matmul"});
  endfunction

  // ---- Sampling methods ----

  function void sample_reg(int unsigned ch, bit [4:0] off, bit we, bit [3:0] strb, bit unaligned);
    if (!cfg.has_coverage) return;
    cov_reg_ch        = ch;
    cov_reg_off       = off;
    cov_reg_we        = we;
    cov_reg_strb      = strb;
    cov_reg_unaligned = unaligned;
    cg_dma_regs.sample();
  endfunction

  function void sample_slverr(bit we, bit is_ch3);
    if (!cfg.has_coverage) return;
    cov_slv_we  = we;
    cov_slv_ch3 = is_ch3;
    cg_dma_slverr.sample();
  endfunction

  function void sample_busy_wr(int unsigned ch, bit [4:0] off, bit start_bit);
    if (!cfg.has_coverage) return;
    cov_busy_ch    = ch;
    cov_busy_off   = off;
    cov_busy_start = start_bit;
    cg_dma_busy_wr.sample();
  endfunction

  function void sample_w1c(bit [1:0] mask, bit clr_done, bit clr_err);
    if (!cfg.has_coverage) return;
    cov_is_w1c         = !(clr_done || clr_err);
    cov_w1c_mask       = mask;
    cov_start_clr_done = clr_done;
    cov_start_clr_err  = clr_err;
    cg_dma_w1c.sample();
  endfunction

  function void sample_w1c_race(bit sim_done, bit sim_err);
    if (!cfg.has_coverage) return;
    cov_w1c_sim_done = sim_done;
    cov_w1c_sim_err  = sim_err;
    cg_dma_w1c_race.sample();
  endfunction

  function void sample_cfg(int unsigned ch, bit [31:0] addr, bit [31:0] len, bit [31:0] cnt1,
                           bit [31:0] stride1, bit [31:0] cnt2, bit [31:0] stride2,
                           bit irq_en, bit crosses_4k, dma_simul_e simul);
    if (!cfg.has_coverage) return;
    cov_cfg_ch         = ch;
    cov_len            = len;
    cov_cnt1           = cnt1;
    cov_cnt2           = cnt2;
    cov_stride1        = stride1;
    cov_stride2        = stride2;
    cov_odd8           = (len[3:0] == 4'h8);
    cov_addr_unaligned = |addr[3:0];
    cov_crosses_4k     = crosses_4k;
    cov_irq_en         = irq_en;
    cov_simul          = simul;
    if (stride1 == 0)        cov_s1_rel = 0;
    else if (stride1 == len) cov_s1_rel = 1;
    else if (stride1 > len)  cov_s1_rel = 2;
    else                     cov_s1_rel = 3;
    cg_dma_cfg.sample();
  endfunction

  function void sample_axi(int unsigned ch, bit [7:0] blen, bit [1:0] resp, bit split_4k,
                           int unsigned rem_4k);
    if (!cfg.has_coverage) return;
    cov_axi_ch    = ch;
    cov_burst_len = blen;
    cov_axi_resp  = resp;
    cov_4k_split  = split_4k;
    cov_4k_rem    = rem_4k;
    cg_dma_axi.sample();
  endfunction

  function void sample_rd_err_pos(int unsigned pos);
    if (!cfg.has_coverage) return;
    cov_rd_err_pos = pos;
    cg_dma_rd_err_pos.sample();
  endfunction

  function void sample_r_interleave();
    if (!cfg.has_coverage) return;
    cov_r_interleaved = 1'b1;
    cg_dma_r_interleave.sample();
  endfunction

  function void sample_stream_ab(int unsigned ch, int unsigned stall);
    if (!cfg.has_coverage) return;
    cov_ab_ch    = ch;
    cov_ab_stall = stall;
    cg_dma_stream_ab.sample();
  endfunction

  function void sample_stream_c(int unsigned gap, int unsigned stall);
    if (!cfg.has_coverage) return;
    cov_c_gap   = gap;
    cov_c_stall = stall;
    cg_dma_stream_c.sample();
  endfunction

  function void sample_outcome(int unsigned ch, bit irq_en, bit is_err);
    if (!cfg.has_coverage) return;
    cov_out_ch     = ch;
    cov_out_irq_en = irq_en;
    cov_out_err    = is_err;
    cg_dma_irq_ctrl.sample();
  endfunction

  function void sample_irq_event(bit multi, int unsigned toggle_dir);
    if (!cfg.has_coverage) return;
    cov_irq_multi  = multi;
    cov_irq_toggle = toggle_dir;
    cg_dma_irq_events.sample();
  endfunction

  function void sample_b2b(int unsigned ch);
    if (!cfg.has_coverage) return;
    cov_is_b2b   = 1'b1;
    cov_is_recov = 1'b0;
    cov_b2b_ch   = ch;
    cg_dma_lifecycle.sample();
  endfunction

  function void sample_recovery(int unsigned ch, bit is_decerr);
    if (!cfg.has_coverage) return;
    cov_is_b2b       = 1'b0;
    cov_is_recov     = 1'b1;
    cov_recov_ch     = ch;
    cov_recov_decerr = is_decerr;
    cg_dma_lifecycle.sample();
  endfunction

  function void sample_matmul_shape(int unsigned shape);
    if (!cfg.has_coverage) return;
    cov_matmul_shape = shape;
    cg_dma_matmul.sample();
  endfunction

  // Continuous RTL-internal sampling (FIFO occupancy/ops, AR arbiter contention, reset FSM states).
  task run_phase(uvm_phase phase);
    bit          prev_rst_n = 1'b0;
    bit [2:0]    prev_rd_a, prev_rd_b, prev_wr_c, prev_addr;
    if (!cfg.has_coverage || cfg.gls || cfg.tb_vif == null) return;
    forever begin
      @(cfg.tb_vif.cb);
      if (cfg.tb_vif.cb.rst_n !== 1'b1) begin
        if (prev_rst_n) begin
          cov_rst_rd_state = prev_rd_a;
          cov_rst_wr_state = prev_wr_c;
          cov_rst_addr_run = |prev_addr;
          cg_dma_reset.sample();
          if (prev_rd_b != prev_rd_a) begin
            cov_rst_rd_state = prev_rd_b;
            cg_dma_reset.sample();
          end
        end
        prev_rst_n = 1'b0;
        continue;
      end
      prev_rst_n = 1'b1;
      prev_rd_a  = cfg.tb_vif.cb.rd_a_state;
      prev_rd_b  = cfg.tb_vif.cb.rd_b_state;
      prev_wr_c  = cfg.tb_vif.cb.wr_c_state;
      prev_addr  = cfg.tb_vif.cb.addr_state;

      // AR round-robin contention and stall lock
      if (cfg.tb_vif.cb.rd_ar_valid == 2'b11) begin
        cov_arb_prio   = cfg.tb_vif.cb.ar_prio_q;
        cov_arb_locked = cfg.tb_vif.cb.ar_lock_q;
        cg_dma_arb.sample();
      end else if (cfg.tb_vif.cb.ar_lock_q) begin
        cov_arb_prio   = cfg.tb_vif.cb.ar_prio_q;
        cov_arb_locked = 1'b1;
        cg_dma_arb.sample();
      end

      // Per-channel FIFO occupancy & ops
      sample_fifo_ch(0, cfg.tb_vif.cb.rd_a_fifo_cnt,
                     cfg.tb_vif.cb.rd_a_fifo_push, cfg.tb_vif.cb.rd_a_fifo_pop);
      sample_fifo_ch(1, cfg.tb_vif.cb.rd_b_fifo_cnt,
                     cfg.tb_vif.cb.rd_b_fifo_push, cfg.tb_vif.cb.rd_b_fifo_pop);
      sample_fifo_ch(2, cfg.tb_vif.cb.wr_c_fifo_cnt,
                     cfg.tb_vif.cb.wr_c_fifo_push, cfg.tb_vif.cb.wr_c_fifo_pop);

      if (cfg.tb_vif.cb.rd_a_odd_pop) begin
        cov_ab_ch   = 0;
        cov_odd_pop = 1'b1;
        cg_dma_odd_pop.sample();
      end
      if (cfg.tb_vif.cb.rd_b_odd_pop) begin
        cov_ab_ch   = 1;
        cov_odd_pop = 1'b1;
        cg_dma_odd_pop.sample();
      end
    end
  endtask

  protected function void sample_fifo_ch(int unsigned ch, bit [4:0] cnt, bit push, bit pop);
    cov_fifo_ch  = ch;
    cov_fifo_occ = (cnt == 0) ? 0 : ((cnt == dma_pkg::FIFO_DEPTH[4:0]) ? 2 : 1);
    cov_fifo_op  = {push, pop};
    cg_dma_fifo.sample();
  endfunction

  function void report_phase(uvm_phase phase);
    if (!cfg.has_coverage) return;
    `uvm_info("COV", $sformatf(
      "regs %.1f%% slverr %.1f%% busy_wr %.1f%% w1c %.1f%% cfg %.1f%% axi %.1f%% rd_err_pos %.1f%% arb %.1f%% ab %.1f%% c %.1f%% irq %.1f%% life %.1f%% rst %.1f%% mm %.1f%%",
      cg_dma_regs.get_coverage(), cg_dma_slverr.get_coverage(), cg_dma_busy_wr.get_coverage(),
      cg_dma_w1c.get_coverage(), cg_dma_cfg.get_coverage(), cg_dma_axi.get_coverage(),
      cg_dma_rd_err_pos.get_coverage(), cg_dma_arb.get_coverage(),
      cg_dma_stream_ab.get_coverage(), cg_dma_stream_c.get_coverage(),
      cg_dma_irq_ctrl.get_coverage(), cg_dma_lifecycle.get_coverage(),
      cg_dma_reset.get_coverage(), cg_dma_matmul.get_coverage()), UVM_LOW)
  endfunction

endclass
