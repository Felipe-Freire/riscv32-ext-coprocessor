// Clocks, reset and pins of the soc_top testbench. The test sets the periods and the phase of
// clk_acc_i before clocks_on. reset() asserts rst_ni (asynchronous) and releases it on a falling
// edge of clk; soc_top synchronizes the release itself (prim_rst_sync). cycles counts clk_i edges
// since the release. gpio_o is the end of a run (rtl/top/README.md#test-protocol); gpio_i is
// gpio_o inverted unless the test drives it (gpio_drive).
interface top_tb_if;

  realtime sys_period = 10ns;
  realtime acc_period = 10ns;
  realtime acc_phase  = 0ns;
  bit      clocks_on  = 1'b0;

  logic clk     = 1'b0;
  logic clk_acc = 1'b0;
  logic rst_n   = 1'b0;

  logic [31:0] gpio_o;
  logic [31:0] gpio_i;
  bit          gpio_drive = 1'b0;
  logic [31:0] gpio_value = '0;

  // Internal RTL observability signals (tied to safe idle constants at gate level).
  logic       cop_busy;
  logic       cop_a_empty;
  logic       cop_b_empty;
  logic       cop_c_empty;
  logic [2:0] dma_busy;

  longint unsigned cycles = 0;

  clocking cb @(posedge clk);
    default input #1step;
    input rst_n, gpio_o, gpio_i, cop_busy, cop_a_empty, cop_b_empty, cop_c_empty, dma_busy;
  endclocking

  always @(posedge clk) begin
    if (rst_n) cycles <= cycles + 1;
  end

  task automatic reset(int unsigned clk_cycles);
    rst_n = 1'b0;
    repeat (clk_cycles) @(posedge clk);
    @(negedge clk);
    rst_n = 1'b1;
  endtask

  task automatic delay_ns(int unsigned ns);
    #(ns * 1ns);
  endtask

endinterface
