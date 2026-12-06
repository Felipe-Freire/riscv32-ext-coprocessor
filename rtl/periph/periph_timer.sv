// RISC-V machine timer (rtl/periph/README.md#timer): a 64-bit mtime that counts clk_i cycles, a
// 64-bit mtimecmp, and irq_o (MTIP) high while mtime >= mtimecmp. AXI4-Lite 32-bit slave of the
// control crossbar, window of 4 KiB, offset in the low 12 bits of the address:
//
//   0x00 MTIME_LO     RW  mtime[31:0]
//   0x04 MTIME_HI     RW  mtime[63:32]
//   0x08 MTIMECMP_LO  RW  mtimecmp[31:0],  reset 0xFFFF_FFFF
//   0x0C MTIMECMP_HI  RW  mtimecmp[63:32], reset 0xFFFF_FFFF
//
// Any other offset answers SLVERR and changes nothing. Writes honor WSTRB. A write to a half of
// mtime replaces that half, and the count of that cycle with it; the other half keeps counting.
// irq_o is registered: it follows mtime >= mtimecmp one cycle later, so a 64-bit comparison never
// reaches the interrupt logic of the core combinationally.
//
// Software reads the 64-bit mtime as HI, LO, HI again until both HI agree, and writes mtimecmp as
// MTIMECMP_LO = 0xFFFF_FFFF, then MTIMECMP_HI, then MTIMECMP_LO, so the intermediate value never
// triggers a spurious interrupt (the RISC-V privileged specification, mtimecmp).
//
// One access at a time per channel, as the other register files: AW and W are taken together, and
// a new read or write waits until the response of the previous one is taken.
module periph_timer
  import soc_pkg::*;
#(
  parameter int unsigned AddrWidth = 12,
  parameter type         reg_req_t = axil_req_t,
  parameter type         reg_rsp_t = axil_rsp_t
) (
  input  logic     clk_i,
  input  logic     rst_ni,

  input  reg_req_t reg_req_i,
  output reg_rsp_t reg_rsp_o,

  output logic     irq_o
);

  localparam logic [AddrWidth-1:0] RegMtimeLo    = 'h00;
  localparam logic [AddrWidth-1:0] RegMtimeHi    = 'h04;
  localparam logic [AddrWidth-1:0] RegMtimecmpLo = 'h08;
  localparam logic [AddrWidth-1:0] RegMtimecmpHi = 'h0C;

  localparam logic [1:0] RespOkay   = 2'b00;
  localparam logic [1:0] RespSlvErr = 2'b10;

  logic [63:0] mtime_q, mtimecmp_q;
  logic        irq_q;

  function automatic logic [31:0] write_masked(input logic [31:0] old_val, input logic [31:0] wdata,
                                               input logic [3:0] wstrb);
    logic [31:0] res = old_val;
    for (int i = 0; i < 4; i++) begin
      if (wstrb[i]) res[8*i +: 8] = wdata[8*i +: 8];
    end
    return res;
  endfunction

  function automatic logic known(input logic [AddrWidth-1:0] off);
    return off inside {RegMtimeLo, RegMtimeHi, RegMtimecmpLo, RegMtimecmpHi};
  endfunction

  // ---- Write channel --------------------------------------------------------------------------

  logic                 wr_fire, b_valid_q;
  logic [1:0]           b_resp_q;
  logic [AddrWidth-1:0] wr_off;
  logic [63:0]          mtime_inc;

  assign wr_fire   = reg_req_i.aw_valid && reg_req_i.w_valid && !b_valid_q;
  assign wr_off    = {reg_req_i.aw.addr[AddrWidth-1:2], 2'b00};
  assign mtime_inc = mtime_q + 64'd1;

  always_ff @(posedge clk_i or negedge rst_ni) begin : b_chan
    if (!rst_ni) begin
      b_valid_q <= 1'b0;
      b_resp_q  <= RespOkay;
    end else if (wr_fire) begin
      b_valid_q <= 1'b1;
      b_resp_q  <= known(wr_off) ? RespOkay : RespSlvErr;
    end else if (reg_req_i.b_ready) begin
      b_valid_q <= 1'b0;
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin : timer_regs
    if (!rst_ni) begin
      mtime_q    <= '0;
      mtimecmp_q <= '1;
      irq_q      <= 1'b0;
    end else begin
      mtime_q <= mtime_inc;
      if (wr_fire) begin
        unique case (wr_off)
          RegMtimeLo:    mtime_q[31:0]     <= write_masked(mtime_q[31:0], reg_req_i.w.data,
                                                           reg_req_i.w.strb);
          RegMtimeHi:    mtime_q[63:32]    <= write_masked(mtime_q[63:32], reg_req_i.w.data,
                                                           reg_req_i.w.strb);
          RegMtimecmpLo: mtimecmp_q[31:0]  <= write_masked(mtimecmp_q[31:0], reg_req_i.w.data,
                                                           reg_req_i.w.strb);
          RegMtimecmpHi: mtimecmp_q[63:32] <= write_masked(mtimecmp_q[63:32], reg_req_i.w.data,
                                                           reg_req_i.w.strb);
          default: ;
        endcase
        // The half that is not written keeps counting: mtime_inc above.
      end
      irq_q <= mtime_q >= mtimecmp_q;
    end
  end

  assign irq_o = irq_q;

  // ---- Read channel ---------------------------------------------------------------------------

  logic                 rd_fire, r_valid_q;
  logic [1:0]           r_resp_q;
  logic [31:0]          rd_data, r_data_q;
  logic [AddrWidth-1:0] rd_off;

  assign rd_fire = reg_req_i.ar_valid && !r_valid_q;
  assign rd_off  = {reg_req_i.ar.addr[AddrWidth-1:2], 2'b00};

  always_comb begin : rd_mux
    unique case (rd_off)
      RegMtimeLo:    rd_data = mtime_q[31:0];
      RegMtimeHi:    rd_data = mtime_q[63:32];
      RegMtimecmpLo: rd_data = mtimecmp_q[31:0];
      RegMtimecmpHi: rd_data = mtimecmp_q[63:32];
      default:       rd_data = '0;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin : r_chan
    if (!rst_ni) begin
      r_valid_q <= 1'b0;
      r_data_q  <= '0;
      r_resp_q  <= RespOkay;
    end else if (rd_fire) begin
      r_valid_q <= 1'b1;
      r_data_q  <= rd_data;
      r_resp_q  <= known(rd_off) ? RespOkay : RespSlvErr;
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
