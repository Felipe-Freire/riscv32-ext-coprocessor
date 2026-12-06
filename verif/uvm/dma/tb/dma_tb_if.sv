// Clock, reset, interrupt and optional RTL-internal observability interface for tb_dma.
// Under GLS, internal observability wires are tied to 0 so tests fall back cleanly to pin-level
// checks and register polling.
interface dma_tb_if;

  logic       clk        = 1'b0;
  logic       rst_n      = 1'b0;
  bit         clocks_on  = 1'b0;
  realtime    sys_period = 10ns;

  // DUT interrupt pin
  logic       irq_o;

  // RTL-only internal observability (tied to 0 at gate level)
  logic [2:0] dma_busy;
  logic [2:0] ch_start;
  logic [2:0] ch_done;
  logic [2:0] ch_err;
  logic [2:0] rd_a_state;
  logic [2:0] rd_b_state;
  logic [2:0] wr_c_state;
  logic [2:0] addr_state;
  logic [1:0] rd_ar_valid;
  logic       ar_prio_q;
  logic       ar_lock_q;
  logic [4:0] rd_a_fifo_cnt;
  logic [4:0] rd_b_fifo_cnt;
  logic [4:0] wr_c_fifo_cnt;
  logic       rd_a_fifo_push, rd_a_fifo_pop;
  logic       rd_b_fifo_push, rd_b_fifo_pop;
  logic       wr_c_fifo_push, wr_c_fifo_pop;
  logic       rd_a_odd_pop, rd_b_odd_pop;

  clocking cb @(posedge clk);
    default input #1step;
    input rst_n, irq_o, dma_busy, ch_start, ch_done, ch_err, rd_a_state, rd_b_state, wr_c_state,
          addr_state, rd_ar_valid, ar_prio_q, ar_lock_q, rd_a_fifo_cnt, rd_b_fifo_cnt,
          wr_c_fifo_cnt, rd_a_fifo_push, rd_a_fifo_pop, rd_b_fifo_push, rd_b_fifo_pop,
          wr_c_fifo_push, wr_c_fifo_pop, rd_a_odd_pop, rd_b_odd_pop;
  endclocking

  task automatic wait_cycles(int unsigned n);
    repeat (n) @(cb);
  endtask

  task automatic pulse_reset(int unsigned cycles = 4, realtime async_offset = 0ns);
    if (async_offset > 0ns) #(async_offset);
    rst_n = 1'b0;
    repeat (cycles) @(negedge clk);
    rst_n = 1'b1;
    @(cb);
  endtask

endinterface
