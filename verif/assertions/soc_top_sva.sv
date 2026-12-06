// System-level SVA properties bound to soc_top and its peripherals (verification plan 2.2.1):
//   - No X on external outputs (gpio_o) and internal interrupt lines after reset;
//   - L2 banks never answer with a bus error (SLVERR/DECERR);
//   - Any DMA AXI4 error response on the data crossbar is DECERR (unmapped address);
//   - Timer irq_o reflects (mtime >= mtimecmp) one cycle later (TMR-02);
//   - DMA irq_o matches |(irq_en & (done | err)) every cycle, DONE/ERR pulses are mutually
//     exclusive, and BUSY clears on DONE/ERR even on same-cycle zero-length START (DMA-06, DMA-08).
//
// Bound only at RTL (left out at gate level where internal nets/hierarchy may be optimized).

module soc_top_sva
  import soc_pkg::*;
(
  input logic                            clk_i,
  input logic                            rst_ni,
  input logic [31:0]                     gpio_o,
  input logic                            irq_timer,
  input logic                            irq_external,
  input axi_mst_rsp_t                    dma_rsp,
  input axi_slv_rsp_t [DATA_NUM_SLV-1:0] l2_rsp
);

  default clocking cb @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  a_gpio_o_known: assert property (!$isunknown(gpio_o))
    else $error("soc_top: gpio_o contains X after reset");

  a_irq_known: assert property (!$isunknown({irq_timer, irq_external}))
    else $error("soc_top: irq_timer or irq_external is X after reset");

  for (genvar b = 0; b < DATA_NUM_SLV; b++) begin : gen_l2_chk
    a_l2_b_okay: assert property (l2_rsp[b].b_valid |-> (l2_rsp[b].b.resp == 2'b00))
      else $error("soc_top: L2 bank %0d returned non-OKAY BRESP %0d", b, l2_rsp[b].b.resp);

    a_l2_r_okay: assert property (l2_rsp[b].r_valid |-> (l2_rsp[b].r.resp == 2'b00))
      else $error("soc_top: L2 bank %0d returned non-OKAY RRESP %0d", b, l2_rsp[b].r.resp);
  end

  a_dma_b_resp_valid: assert property (dma_rsp.b_valid |-> (dma_rsp.b.resp inside {2'b00, 2'b11}))
    else $error("soc_top: DMA received unexpected BRESP %0d", dma_rsp.b.resp);

  a_dma_r_resp_valid: assert property (dma_rsp.r_valid |-> (dma_rsp.r.resp inside {2'b00, 2'b11}))
    else $error("soc_top: DMA received unexpected RRESP %0d", dma_rsp.r.resp);

endmodule

module periph_timer_sva (
  input logic        clk_i,
  input logic        rst_ni,
  input logic [63:0] mtime_q,
  input logic [63:0] mtimecmp_q,
  input logic        irq_o
);

  default clocking cb @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  // irq_o is registered from (mtime_q >= mtimecmp_q) on each clock edge (rtl/periph/periph_timer.sv).
  a_irq_follows_cmp: assert property ($past(rst_ni) |-> (irq_o === $past(mtime_q >= mtimecmp_q)))
    else $error("periph_timer: irq_o (%b) does not match previous (mtime >= mtimecmp)", irq_o);

endmodule

module dma_regs_sva
  import dma_pkg::*;
(
  input logic                    clk_i,
  input logic                    rst_ni,
  input logic [NUM_CHANNELS-1:0] ch_done_i,
  input logic [NUM_CHANNELS-1:0] ch_err_i,
  input logic [NUM_CHANNELS-1:0] irq_en_q,
  input logic [NUM_CHANNELS-1:0] busy_q,
  input logic [NUM_CHANNELS-1:0] done_q,
  input logic [NUM_CHANNELS-1:0] err_q,
  input logic                    irq_o
);

  default clocking cb @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  a_irq_matches: assert property (irq_o === (|(irq_en_q & (done_q | err_q))))
    else $error("dma_regs: irq_o (%b) != |(irq_en %b & (done %b | err %b))",
                irq_o, irq_en_q, done_q, err_q);

  for (genvar c = 0; c < NUM_CHANNELS; c++) begin : gen_ch
    a_done_err_mutex: assert property (!(ch_done_i[c] && ch_err_i[c]))
      else $error("dma_regs ch%0d: ch_done_i and ch_err_i asserted simultaneously", c);

    a_busy_clear_on_done_err: assert property ((ch_done_i[c] || ch_err_i[c]) |=> !busy_q[c])
      else $error("dma_regs ch%0d: busy_q remained high after ch_done_i/ch_err_i", c);
  end

endmodule

`ifndef GLS
bind soc_top soc_top_sva u_soc_top_sva (
  .clk_i       (clk_i       ),
  .rst_ni      (rst_n       ),
  .gpio_o      (gpio_o      ),
  .irq_timer   (irq_timer   ),
  .irq_external(irq_external),
  .dma_rsp     (dma_rsp     ),
  .l2_rsp      (l2_rsp      )
);

bind periph_timer periph_timer_sva u_periph_timer_sva (
  .clk_i     (clk_i     ),
  .rst_ni    (rst_ni    ),
  .mtime_q   (mtime_q   ),
  .mtimecmp_q(mtimecmp_q),
  .irq_o     (irq_o     )
);

bind dma_regs dma_regs_sva u_dma_regs_sva (
  .clk_i    (clk_i    ),
  .rst_ni   (rst_ni   ),
  .ch_done_i(ch_done_i),
  .ch_err_i (ch_err_i ),
  .irq_en_q (irq_en_q ),
  .busy_q   (busy_q   ),
  .done_q   (done_q   ),
  .err_q    (err_q    ),
  .irq_o    (irq_o    )
);
`endif
