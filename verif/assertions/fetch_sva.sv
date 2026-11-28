// Fetch-port checker, bound to the core side of bus_fetch_demux: the contract of
// rtl/core/README.md#ports that the instruction memories and the demux keep together (BUS-05,
// CORE-02 of the verification plan).
//
//   - one cycle after a request, the instruction and instr_err are known;
//   - while the request is low, both hold the value they had;
//   - instr_err is set exactly for a fetch outside the Boot ROM and the I-TCM, and then the
//     instruction is 0.
//
// The bind is left out at gate level, where the netlist need not keep the demux.
module fetch_sva
  import soc_pkg::*;
(
  input logic        clk_i,
  input logic        rst_ni,
  input logic        req,
  input logic [31:0] addr,
  input logic [31:0] rdata,
  input logic        err
);

  default clocking cb @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  function automatic bit in_map(input logic [31:0] a);
    return (a >= BOOT_ROM_BASE && a < BOOT_ROM_BASE + BOOT_ROM_SIZE) ||
           (a >= ITCM_BASE && a < ITCM_BASE + ITCM_SIZE);
  endfunction

  a_known: assert property (req |=> !$isunknown({rdata, err}))
    else $error("fetch: instruction or err unknown one cycle after the request");

  a_held: assert property (!req |=> $stable(rdata) && $stable(err))
    else $error("fetch: instruction or err changed while the request was low");

  a_err: assert property (req |=> err == !in_map($past(addr)))
    else $error("fetch: err %b for a fetch of 0x%08h", err, $past(addr));

  a_err_data: assert property (err |-> rdata == '0)
    else $error("fetch: instruction 0x%08h with err", rdata);

endmodule

`ifndef GLS
bind bus_fetch_demux fetch_sva u_fetch_sva (
  .clk_i (clk_i        ),
  .rst_ni(rst_ni       ),
  .req   (instr_req_i  ),
  .addr  (instr_addr_i ),
  .rdata (instr_rdata_o),
  .err   (instr_err_o  )
);
`endif
