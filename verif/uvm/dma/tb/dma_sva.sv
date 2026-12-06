// Block-level SVA properties bound to dma_top and its submodules (DMA-01 to DMA-06).
// Bound only at RTL (excluded at gate level under `ifdef GLS).

module dma_regs_sva
  import dma_pkg::*;
(
  input logic                           clk_i,
  input logic                           rst_ni,
  input dma_ch_cfg_t [NUM_CHANNELS-1:0] ch_cfg_o,
  input logic        [NUM_CHANNELS-1:0] ch_start_o,
  input logic        [NUM_CHANNELS-1:0] ch_done_i,
  input logic        [NUM_CHANNELS-1:0] ch_err_i,
  input logic        [NUM_CHANNELS-1:0] irq_en_q,
  input logic        [NUM_CHANNELS-1:0] busy_q,
  input logic        [NUM_CHANNELS-1:0] done_q,
  input logic        [NUM_CHANNELS-1:0] err_q,
  input logic                           irq_o
);

  default clocking cb @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  // DMA-06: level-sensitive interrupt output matches enabled DONE/ERR flags every cycle.
  a_irq_known: assert property (!$isunknown(irq_o))
    else $error("dma_regs: irq_o is unknown after reset");

  a_irq_matches: assert property (irq_o === (|(irq_en_q & (done_q | err_q))))
    else $error("dma_regs: irq_o (%b) != |(irq_en %b & (done %b | err %b))",
                irq_o, irq_en_q, done_q, err_q);

  for (genvar c = 0; c < NUM_CHANNELS; c++) begin : gen_ch
    // DONE and ERR pulses are mutually exclusive.
    a_done_err_mutex: assert property (!(ch_done_i[c] && ch_err_i[c]))
      else $error("dma_regs ch%0d: ch_done_i and ch_err_i asserted simultaneously", c);

    // START is never accepted while BUSY.
    a_no_start_when_busy: assert property (busy_q[c] |-> !ch_start_o[c])
      else $error("dma_regs ch%0d: ch_start_o pulsed while busy_q is high", c);

    // BUSY clears on DONE or ERR even when pulsed on the same cycle as START (zero-length start).
    a_busy_clear_on_done_err: assert property ((ch_done_i[c] || ch_err_i[c]) |=> !busy_q[c])
      else $error("dma_regs ch%0d: busy_q remained high after ch_done_i/ch_err_i", c);

    // BUSY asserts on accepted START unless completed/errored on the same cycle.
    a_busy_set_on_start: assert property (
      (ch_start_o[c] && !ch_done_i[c] && !ch_err_i[c]) |=> busy_q[c])
      else $error("dma_regs ch%0d: busy_q failed to assert after ch_start_o", c);

    // Hardware completion/error wins over software W1C in the same cycle.
    a_done_set_wins: assert property (ch_done_i[c] |=> done_q[c])
      else $error("dma_regs ch%0d: done_q not set after ch_done_i pulse", c);

    a_err_set_wins: assert property (ch_err_i[c] |=> err_q[c])
      else $error("dma_regs ch%0d: err_q not set after ch_err_i pulse", c);

    // Configuration registers and IRQ_EN stay immutable while BUSY (DMA-01).
    a_cfg_stable_when_busy: assert property (
      busy_q[c] |=> $stable(ch_cfg_o[c]) && $stable(irq_en_q[c]))
      else $error("dma_regs ch%0d: configuration or irq_en changed while BUSY", c);
  end

endmodule

module dma_addr_gen_sva
  import dma_pkg::*;
#(
  parameter int unsigned MaxBurstBeats = MAX_BURST_BEATS
) (
  input logic        clk_i,
  input logic        rst_ni,
  input logic        abort_i,
  input logic        cmd_valid_o,
  input logic        cmd_ready_i,
  input logic [31:0] cmd_addr_o,
  input logic [7:0]  cmd_len_o,
  input logic        cmd_last_o
);

  default clocking cb @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  a_no_4k_cross: assert property (
    cmd_valid_o |-> (({1'b0, cmd_addr_o[11:4]} + {1'b0, cmd_len_o} + 9'd1) <= 9'd256))
    else $error("dma_addr_gen: burst addr=0x%08h len=%0d crosses 4 KiB boundary",
                cmd_addr_o, cmd_len_o);

  a_max_burst: assert property (cmd_valid_o |-> (cmd_len_o < MaxBurstBeats[7:0]))
    else $error("dma_addr_gen: cmd_len_o=%0d >= MaxBurstBeats=%0d", cmd_len_o, MaxBurstBeats);

  a_cmd_hold: assert property (
    cmd_valid_o && !cmd_ready_i && !abort_i |=> cmd_valid_o && $stable({cmd_addr_o, cmd_len_o, cmd_last_o}))
    else $error("dma_addr_gen: command dropped or changed before cmd_ready_i");

endmodule

module dma_rd_ch_sva
  import dma_pkg::*;
#(
  parameter int unsigned FifoDepth = FIFO_DEPTH
) (
  input logic                       clk_i,
  input logic                       rst_ni,
  input logic                       fifo_push,
  input logic                       fifo_pop,
  input logic                       fifo_flush,
  input logic [$clog2(FifoDepth):0] fifo_cnt_q
);

  localparam int unsigned CntW = $clog2(FifoDepth) + 1;

  default clocking cb @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  a_fifo_range: assert property (fifo_cnt_q <= CntW'(FifoDepth))
    else $error("dma_rd_ch: fifo_cnt_q=%0d exceeded depth %0d", fifo_cnt_q, FifoDepth);

  a_fifo_no_overflow: assert property (
    !fifo_flush |-> !(fifo_push && !fifo_pop && (fifo_cnt_q == CntW'(FifoDepth))))
    else $error("dma_rd_ch: FIFO overflow");

  a_fifo_no_underflow: assert property (
    !fifo_flush |-> !(fifo_pop && !fifo_push && (fifo_cnt_q == '0)))
    else $error("dma_rd_ch: FIFO underflow");

endmodule

module dma_wr_ch_sva
  import dma_pkg::*;
#(
  parameter int unsigned FifoDepth = FIFO_DEPTH
) (
  input logic                       clk_i,
  input logic                       rst_ni,
  input dma_wr_state_e              state_q,
  input logic                       cmd_valid,
  input logic                       done_o,
  input logic                       fifo_push,
  input logic                       fifo_pop,
  input logic                       fifo_flush,
  input logic [$clog2(FifoDepth):0] fifo_cnt_q
);

  localparam int unsigned CntW = $clog2(FifoDepth) + 1;

  default clocking cb @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  a_fifo_range: assert property (fifo_cnt_q <= CntW'(FifoDepth))
    else $error("dma_wr_ch: fifo_cnt_q=%0d exceeded depth %0d", fifo_cnt_q, FifoDepth);

  a_fifo_no_overflow: assert property (
    !fifo_flush |-> !(fifo_push && !fifo_pop && (fifo_cnt_q == CntW'(FifoDepth))))
    else $error("dma_wr_ch: FIFO overflow");

  a_fifo_no_underflow: assert property (
    !fifo_flush |-> !(fifo_pop && !fifo_push && (fifo_cnt_q == '0)))
    else $error("dma_wr_ch: FIFO underflow");

  a_wr_waitdat_cmd_valid: assert property ((state_q == WrWaitDat) |-> cmd_valid)
    else $error("dma_wr_ch: WrWaitDat entered with cmd_valid==0");

  a_wr_done_fifo_empty: assert property (done_o |-> (fifo_cnt_q == '0))
    else $error("dma_wr_ch: DONE asserted with %0d residual beat(s) in FIFO", fifo_cnt_q);

endmodule

module dma_top_sva
  import dma_pkg::*;
(
  input logic         clk_i,
  input logic         rst_ni,
  input dma_axi_req_t axi_req_o,
  input dma_axi_rsp_t axi_rsp_i,
  input logic [1:0]   rd_ar_valid,
  input logic         ar_prio_q,
  input logic         ar_lock_q,
  input logic         ar_grant
);

  default clocking cb @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  // DMA-03: fixed AXI4 master attributes
  a_ar_attrs: assert property (
    axi_req_o.ar_valid |-> (axi_req_o.ar.size == AXI_SIZE_16B) &&
                           (axi_req_o.ar.burst == AXI_BURST_INCR) &&
                           (axi_req_o.ar.id inside {2'd0, 2'd1}))
    else $error("dma_top: illegal AR attrs id=%0d size=%0d burst=%0d",
                axi_req_o.ar.id, axi_req_o.ar.size, axi_req_o.ar.burst);

  a_aw_attrs: assert property (
    axi_req_o.aw_valid |-> (axi_req_o.aw.size == AXI_SIZE_16B) &&
                           (axi_req_o.aw.burst == AXI_BURST_INCR) &&
                           (axi_req_o.aw.id == 2'd0))
    else $error("dma_top: illegal AW attrs id=%0d size=%0d burst=%0d",
                axi_req_o.aw.id, axi_req_o.aw.size, axi_req_o.aw.burst);

  a_w_strb_full: assert property (
    axi_req_o.w_valid |-> (axi_req_o.w.strb == {AXI_STRB_W{1'b1}}))
    else $error("dma_top: unexpected WSTRB 0x%04h", axi_req_o.w.strb);

  // Round-robin AR arbiter stability and fairness
  a_ar_arb_lock_stable: assert property (
    axi_req_o.ar_valid && !axi_rsp_i.ar_ready |=> axi_req_o.ar_valid && $stable(ar_grant))
    else $error("dma_top: AR arbiter switched grant while stalled");

  a_ar_arb_rr_fair: assert property (
    (rd_ar_valid == 2'b11) && !ar_lock_q |-> (ar_grant == ar_prio_q))
    else $error("dma_top: AR arbiter violated round-robin priority");

  a_ar_arb_prio_toggle: assert property (
    axi_req_o.ar_valid && axi_rsp_i.ar_ready |=> (ar_prio_q == ~$past(ar_grant)))
    else $error("dma_top: AR arbiter failed to flip ar_prio_q after handshake");

endmodule

`ifndef GLS
bind dma_regs dma_regs_sva u_dma_regs_sva (
  .clk_i     (clk_i     ),
  .rst_ni    (rst_ni    ),
  .ch_cfg_o  (ch_cfg_o  ),
  .ch_start_o(ch_start_o),
  .ch_done_i (ch_done_i ),
  .ch_err_i  (ch_err_i  ),
  .irq_en_q  (irq_en_q  ),
  .busy_q    (busy_q    ),
  .done_q    (done_q    ),
  .err_q     (err_q     ),
  .irq_o     (irq_o     )
);

bind dma_addr_gen dma_addr_gen_sva #(
  .MaxBurstBeats(MaxBurstBeats)
) u_dma_addr_gen_sva (
  .clk_i      (clk_i      ),
  .rst_ni     (rst_ni     ),
  .abort_i    (abort_i    ),
  .cmd_valid_o(cmd_valid_o),
  .cmd_ready_i(cmd_ready_i),
  .cmd_addr_o (cmd_addr_o ),
  .cmd_len_o  (cmd_len_o  ),
  .cmd_last_o (cmd_last_o )
);

bind dma_rd_ch dma_rd_ch_sva #(
  .FifoDepth(FifoDepth)
) u_dma_rd_ch_sva (
  .clk_i     (clk_i     ),
  .rst_ni    (rst_ni    ),
  .fifo_push (fifo_push ),
  .fifo_pop  (fifo_pop  ),
  .fifo_flush(fifo_flush),
  .fifo_cnt_q(fifo_cnt_q)
);

bind dma_wr_ch dma_wr_ch_sva #(
  .FifoDepth(FifoDepth)
) u_dma_wr_ch_sva (
  .clk_i     (clk_i     ),
  .rst_ni    (rst_ni    ),
  .state_q   (state_q   ),
  .cmd_valid (cmd_valid ),
  .done_o    (done_o    ),
  .fifo_push (fifo_push ),
  .fifo_pop  (fifo_pop  ),
  .fifo_flush(fifo_flush),
  .fifo_cnt_q(fifo_cnt_q)
);

bind dma_top dma_top_sva u_dma_top_sva (
  .clk_i      (clk_i      ),
  .rst_ni     (rst_ni     ),
  .axi_req_o  (axi_req_o  ),
  .axi_rsp_i  (axi_rsp_i  ),
  .rd_ar_valid(rd_ar_valid),
  .ar_prio_q  (ar_prio_q  ),
  .ar_lock_q  (ar_lock_q  ),
  .ar_grant   (ar_grant   )
);
`endif
