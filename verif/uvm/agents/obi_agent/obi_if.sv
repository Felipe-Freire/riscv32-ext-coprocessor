// OBI signals of a data port (rtl/core/README.md#ports, soc_pkg obi_req_t / obi_rsp_t), observed by
// obi_agent (and driven on the responder side when is_active == UVM_ACTIVE).
//
// The protocol is checked here, so every port with an interface is checked:
//   - req stays up until gnt, with addr, we, be and (on writes) wdata unchanged;
//   - every rvalid answers an access granted before it, at most MaxOutstanding outstanding;
//   - req, gnt and rvalid are never X, a request is known and a response has a known err (obi_monitor
//     checks the rdata of a read).
interface obi_if #(
  parameter int unsigned MaxOutstanding = 1
) (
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

  clocking cb @(posedge clk_i);
    default input #1step;
    input rst_ni, req, gnt, addr, we, be, wdata, rvalid, rdata, err;
  endclocking

  int unsigned outstanding_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin : outstanding_cnt
    if (!rst_ni) begin
      outstanding_q <= 0;
    end else begin
      outstanding_q <= outstanding_q + (req && gnt) - (rvalid && outstanding_q != 0);
    end
  end

  property p_hold;
    @(posedge clk_i) disable iff (!rst_ni)
    req && !gnt |=> req && $stable({addr, we, be}) && (!we || $stable(wdata));
  endproperty

  hold: assert property (p_hold)
    else $error("%m: req dropped, or the request changed, before gnt");

  rsp_expected: assert property (@(posedge clk_i) disable iff (!rst_ni)
                                 rvalid |-> outstanding_q != 0)
    else $error("%m: rvalid with no access outstanding");

  max_outstanding: assert property (@(posedge clk_i) disable iff (!rst_ni)
                                    outstanding_q <= MaxOutstanding)
    else $error("%m: %0d accesses outstanding, at most %0d", outstanding_q, MaxOutstanding);

  known: assert property (@(posedge clk_i) disable iff (!rst_ni) !$isunknown({req, gnt, rvalid}))
    else $error("%m: req, gnt or rvalid unknown");

  known_req: assert property (@(posedge clk_i) disable iff (!rst_ni)
                              req |-> !$isunknown({addr, we, be}) && (!we || !$isunknown(wdata)))
    else $error("%m: request with unknown addr, we, be or wdata");

  known_rsp: assert property (@(posedge clk_i) disable iff (!rst_ni) rvalid |-> !$isunknown(err))
    else $error("%m: response with unknown err");

endinterface
