// Core fetch-port demux: sends each fetch of the core to the instruction memory of its address
// (FETCH_ADDR_MAP of soc_pkg, decoded by common_cells addr_decode, as bus_obi_demux decodes the data
// port) and returns that memory's word:
//
//   FETCH_TGT_ROM   Boot ROM (mem_bootrom)
//   FETCH_TGT_ITCM  I-TCM (mem_tcm with HoldRdata)
//
// The fetch port has no grant and no response valid (rtl/core/README.md#ports): the instruction
// comes exactly one cycle after the request and is held while the request is low, and so is
// instr_err_o. Both memories hold their output that way, and the target of the last request, and
// whether it was outside the map, are registered only when there is a request, so the response
// holds too. A fetch outside the map reaches no memory and answers err, with rdata 0, which the core
// takes as an instruction access fault.
module bus_fetch_demux
  import soc_pkg::*;
(
  input  logic                           clk_i,
  input  logic                           rst_ni,

  // From the core fetch port
  input  logic                           instr_req_i,
  input  logic [31:0]                    instr_addr_i,
  output logic [31:0]                    instr_rdata_o,
  output logic                           instr_err_o,

  // To the instruction memories, indexed by FETCH_TGT_*
  output logic [FETCH_NUM_TGT-1:0]       tgt_req_o,
  output logic [31:0]                    tgt_addr_o,
  input  logic [FETCH_NUM_TGT-1:0][31:0] tgt_rdata_i
);

  localparam int unsigned IdxW = cf_math_pkg::idx_width(FETCH_NUM_TGT);

  typedef logic [IdxW-1:0] idx_t;

  idx_t idx, idx_q;
  logic dec_valid, err_q;

  addr_decode #(
    .NoIndices(FETCH_NUM_TGT),
    .NoRules  (FETCH_NUM_TGT),
    .addr_t   (logic [31:0] ),
    .rule_t   (rule_t       )
  ) u_decode (
    .addr_i          (instr_addr_i  ),
    .addr_map_i      (FETCH_ADDR_MAP),
    .idx_o           (idx           ),
    .dec_valid_o     (dec_valid     ),
    .dec_error_o     (              ),
    .en_default_idx_i(1'b0          ),
    .default_idx_i   ('0            )
  );

  always_comb begin : route_req
    for (int unsigned t = 0; t < FETCH_NUM_TGT; t++) begin
      tgt_req_o[t] = instr_req_i & dec_valid & (idx == idx_t'(t));
    end
  end
  assign tgt_addr_o = instr_addr_i;

  // The response of the last request, held while there is none.
  always_ff @(posedge clk_i or negedge rst_ni) begin : rsp_sel_reg
    if (!rst_ni) begin
      idx_q <= idx_t'(FETCH_TGT_ROM);
      err_q <= 1'b0;
    end else if (instr_req_i) begin
      idx_q <= idx;
      err_q <= ~dec_valid;
    end
  end

  assign instr_rdata_o = err_q ? 32'h0 : tgt_rdata_i[idx_q];
  assign instr_err_o   = err_q;

endmodule
