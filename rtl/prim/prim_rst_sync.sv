// Reset synchronizer: asserts its output as soon as rst_ni falls, whatever clk_i does, and releases
// it on the second rising edge of clk_i after rst_ni rises, so every flop of the domain leaves reset
// in the same cycle and no recovery or removal time is broken. rst_ni comes from a pin or from
// another domain; rst_no resets the flops of the clk_i domain.
//
// Generic version: two flip-flops with an asynchronous reset. A technology version keeps the module
// and its ports (rtl/prim/README.md). DFT adds a test-mode bypass here.
module prim_rst_sync (
  input  logic clk_i,
  input  logic rst_ni,  // asynchronous, active low
  output logic rst_no   // asserted with rst_ni, released synchronously to clk_i
);

  logic [1:0] sync_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin : sync_regs
    if (!rst_ni) begin
      sync_q <= 2'b00;
    end else begin
      sync_q <= {sync_q[0], 1'b1};
    end
  end

  assign rst_no = sync_q[1];

endmodule
