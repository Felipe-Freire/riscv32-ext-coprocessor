// General-purpose I/O (rtl/periph/README.md#gpio): 32 outputs and 32 inputs of the SoC. AXI4-Lite
// 32-bit slave of the control crossbar, window of 4 KiB, offset in the low 12 bits of the address:
//
//   0x00 GPIO_OUT  RW  drives gpio_o, reset 0
//   0x04 GPIO_IN   RO  gpio_i, through a two-flop synchronizer (two cycles of clk_i late)
//
// Any other offset, and a write to GPIO_IN, answers SLVERR and changes nothing. Writes honor
// WSTRB. The test programs end by writing GPIO_OUT = 0x8000_0000 | code (0: pass,
// sw/common/crt0.S), so the result of a run is on pins of the SoC, at RTL and at gate level.
//
// One access at a time per channel, as the other register files: AW and W are taken together, and
// a new read or write waits until the response of the previous one is taken.
module periph_gpio
  import soc_pkg::*;
#(
  parameter int unsigned AddrWidth = 12,
  parameter type         reg_req_t = axil_req_t,
  parameter type         reg_rsp_t = axil_rsp_t
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  input  reg_req_t    reg_req_i,
  output reg_rsp_t    reg_rsp_o,

  input  logic [31:0] gpio_i,
  output logic [31:0] gpio_o
);

  localparam logic [AddrWidth-1:0] RegOut = 'h00;
  localparam logic [AddrWidth-1:0] RegIn  = 'h04;

  localparam logic [1:0] RespOkay   = 2'b00;
  localparam logic [1:0] RespSlvErr = 2'b10;

  logic [31:0] out_q, in_sync;

  prim_flop_2sync #(
    .Width(32)
  ) u_in_sync (
    .clk_i (clk_i  ),
    .rst_ni(rst_ni ),
    .d_i   (gpio_i ),
    .q_o   (in_sync)
  );

  // ---- Write channel --------------------------------------------------------------------------

  logic                 wr_fire, b_valid_q;
  logic [1:0]           b_resp_q;
  logic [AddrWidth-1:0] wr_off;

  assign wr_fire = reg_req_i.aw_valid && reg_req_i.w_valid && !b_valid_q;
  assign wr_off  = {reg_req_i.aw.addr[AddrWidth-1:2], 2'b00};

  always_ff @(posedge clk_i or negedge rst_ni) begin : b_chan
    if (!rst_ni) begin
      b_valid_q <= 1'b0;
      b_resp_q  <= RespOkay;
    end else if (wr_fire) begin
      b_valid_q <= 1'b1;
      b_resp_q  <= (wr_off == RegOut) ? RespOkay : RespSlvErr;
    end else if (reg_req_i.b_ready) begin
      b_valid_q <= 1'b0;
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin : out_reg
    if (!rst_ni) begin
      out_q <= '0;
    end else if (wr_fire && wr_off == RegOut) begin
      for (int i = 0; i < 4; i++) begin
        if (reg_req_i.w.strb[i]) out_q[8*i +: 8] <= reg_req_i.w.data[8*i +: 8];
      end
    end
  end

  assign gpio_o = out_q;

  // ---- Read channel ---------------------------------------------------------------------------

  logic                 rd_fire, r_valid_q;
  logic [1:0]           r_resp_q;
  logic [31:0]          r_data_q;
  logic [AddrWidth-1:0] rd_off;

  assign rd_fire = reg_req_i.ar_valid && !r_valid_q;
  assign rd_off  = {reg_req_i.ar.addr[AddrWidth-1:2], 2'b00};

  always_ff @(posedge clk_i or negedge rst_ni) begin : r_chan
    if (!rst_ni) begin
      r_valid_q <= 1'b0;
      r_data_q  <= '0;
      r_resp_q  <= RespOkay;
    end else if (rd_fire) begin
      r_valid_q <= 1'b1;
      r_data_q  <= (rd_off == RegOut) ? out_q : (rd_off == RegIn) ? in_sync : '0;
      r_resp_q  <= (rd_off == RegOut || rd_off == RegIn) ? RespOkay : RespSlvErr;
    end else if (reg_req_i.r_ready) begin
      r_valid_q <= 1'b0;
    end
  end

  always_comb begin : drive_rsp
    reg_rsp_o          = '0;
    reg_rsp_o.aw_ready = wr_fire;
    reg_rsp_o.w_ready  = wr_fire;
    reg_rsp_o.b_valid  = b_valid_q;
    reg_rsp_o.b.resp   = b_resp_q;
    reg_rsp_o.ar_ready = !r_valid_q;
    reg_rsp_o.r_valid  = r_valid_q;
    reg_rsp_o.r.data   = r_data_q;
    reg_rsp_o.r.resp   = r_resp_q;
  end

endmodule
