// Two-flop synchronizer: brings a level from another clock domain, or from a pin, into clk_i. Each
// bit is synchronized on its own, so a multi-bit value is only coherent if it changes one bit at a
// time (a Gray code) or stays still for longer than two cycles of clk_i; anything else crosses with
// a handshake or a FIFO. q_o follows d_i two to three edges of clk_i later.
//
// Generic version: two flip-flops per bit. A technology version keeps the module and its ports and
// maps the pair to the synchronizer cell of the kit, with its constraints (rtl/prim/README.md).
module prim_flop_2sync #(
  parameter int unsigned Width      = 1,
  parameter logic [Width-1:0] ResetValue = '0
) (
  input  logic             clk_i,
  input  logic             rst_ni,  // asynchronous, active low, of the clk_i domain
  input  logic [Width-1:0] d_i,
  output logic [Width-1:0] q_o
);

  logic [Width-1:0] sync_q, q_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin : sync_regs
    if (!rst_ni) begin
      sync_q <= ResetValue;
      q_q    <= ResetValue;
    end else begin
      sync_q <= d_i;
      q_q    <= sync_q;
    end
  end

  assign q_o = q_q;

endmodule
