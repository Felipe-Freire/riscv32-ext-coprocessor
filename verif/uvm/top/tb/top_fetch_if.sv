// The fetch port of the core inside soc_top (instr_req / addr / rdata / err), observed by
// top_fetch_monitor. fetch_sva, bound to bus_fetch_demux, checks its protocol.
interface top_fetch_if (
  input logic clk_i,
  input logic rst_ni
);

  logic        req;
  logic [31:0] addr;
  logic [31:0] rdata;
  logic        err;

  clocking cb @(posedge clk_i);
    default input #1step;
    input rst_ni, req, addr, rdata, err;
  endclocking

endinterface
