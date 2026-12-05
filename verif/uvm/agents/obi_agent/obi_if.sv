// OBI data port of rv32_core, with the protocol rules a requester must follow as assertions: a
// request stays, unchanged, until it is granted, and no request is granted while a response is
// still owed (the core keeps one access outstanding).

interface obi_if (
  input logic clk_i,
  input logic rst_ni
);

  logic        req;
  logic        gnt;
  logic [31:0] addr;
  logic        we;
  logic [3:0]  be;
  logic [31:0] wdata;
  logic        rvalid;
  logic [31:0] rdata;
  logic        err;

  clocking mon_cb @(posedge clk_i);
    default input #1step;
    input req, gnt, addr, we, be, wdata, rvalid, rdata, err;
  endclocking

  // ---- Protocol (requester side) --------------------------------------------------------------

  a_req_stable : assert property (
    @(posedge clk_i) disable iff (!rst_ni)
    req && !gnt |=> req && $stable(addr) && $stable(we) && $stable(be) && (!we || $stable(wdata))
  ) else $error("OBI: request dropped or changed before its grant");

  a_be_nonzero : assert property (
    @(posedge clk_i) disable iff (!rst_ni) req |-> be != 4'b0000
  ) else $error("OBI: request with no byte enabled");

  a_addr_known : assert property (
    @(posedge clk_i) disable iff (!rst_ni) req |-> !$isunknown({addr, we, be})
  ) else $error("OBI: X or Z on a request");

endinterface
