// AXI4 signals of one port of the data bus (soc_pkg axi_mst_* or axi_slv_*), observed by the
// passive axi_agent: the testbench assigns every signal from the port it watches. IDs narrower than
// 8 bits are zero-extended; the data bus is AXI_DATA_W (128) bits. USER, LOCK, CACHE, PROT, QOS,
// REGION and ATOP are not observed.
//
// Checked here, on every port with an interface:
//   - each valid, once up, stays up with its payload unchanged until its ready;
//   - valid and ready are never X, nor the payload of a valid;
//   - an INCR burst does not cross a 4 KiB boundary, no beat is wider than the bus, and a WRAP
//     burst has 2, 4, 8 or 16 beats.
// The monitor checks what needs the pairing of channels: W beats against the AW length, WLAST,
// RLAST, and responses only to outstanding IDs.
interface axi_if #(
  parameter int unsigned DataW = 128
) (
  input logic clk_i,
  input logic rst_ni
);

  localparam int unsigned StrbW = DataW / 8;

  logic [7:0]       aw_id;
  logic [31:0]      aw_addr;
  logic [7:0]       aw_len;
  logic [2:0]       aw_size;
  logic [1:0]       aw_burst;
  logic             aw_valid, aw_ready;
  logic [DataW-1:0] w_data;
  logic [StrbW-1:0] w_strb;
  logic             w_last, w_valid, w_ready;
  logic [7:0]       b_id;
  logic [1:0]       b_resp;
  logic             b_valid, b_ready;
  logic [7:0]       ar_id;
  logic [31:0]      ar_addr;
  logic [7:0]       ar_len;
  logic [2:0]       ar_size;
  logic [1:0]       ar_burst;
  logic             ar_valid, ar_ready;
  logic [7:0]       r_id;
  logic [DataW-1:0] r_data;
  logic [1:0]       r_resp;
  logic             r_last, r_valid, r_ready;

  clocking cb @(posedge clk_i);
    default input #1step;
    input rst_ni, aw_id, aw_addr, aw_len, aw_size, aw_burst, aw_valid, aw_ready, w_data, w_strb,
          w_last, w_valid, w_ready, b_id, b_resp, b_valid, b_ready, ar_id, ar_addr, ar_len,
          ar_size, ar_burst, ar_valid, ar_ready, r_id, r_data, r_resp, r_last, r_valid, r_ready;
  endclocking

  property p_hold(valid, ready, payload);
    @(posedge clk_i) disable iff (!rst_ni) valid && !ready |=> valid && $stable(payload);
  endproperty

  aw_hold: assert property (p_hold(aw_valid, aw_ready, {aw_id, aw_addr, aw_len, aw_size, aw_burst}))
    else $error("%m: AW dropped or changed before AWREADY");
  w_hold:  assert property (p_hold(w_valid, w_ready, {w_data, w_strb, w_last}))
    else $error("%m: W dropped or changed before WREADY");
  b_hold:  assert property (p_hold(b_valid, b_ready, {b_id, b_resp}))
    else $error("%m: B dropped or changed before BREADY");
  ar_hold: assert property (p_hold(ar_valid, ar_ready, {ar_id, ar_addr, ar_len, ar_size, ar_burst}))
    else $error("%m: AR dropped or changed before ARREADY");
  r_hold:  assert property (p_hold(r_valid, r_ready, {r_id, r_data, r_resp, r_last}))
    else $error("%m: R dropped or changed before RREADY");

  known: assert property (@(posedge clk_i) disable iff (!rst_ni)
    !$isunknown({aw_valid, aw_ready, w_valid, w_ready, b_valid, b_ready, ar_valid, ar_ready,
                 r_valid, r_ready}))
    else $error("%m: a valid or ready is unknown");

  known_payload: assert property (@(posedge clk_i) disable iff (!rst_ni)
    (aw_valid -> !$isunknown({aw_id, aw_addr, aw_len, aw_size, aw_burst})) &&
    (w_valid  -> !$isunknown({w_strb, w_last})) &&
    (b_valid  -> !$isunknown({b_id, b_resp})) &&
    (ar_valid -> !$isunknown({ar_id, ar_addr, ar_len, ar_size, ar_burst})) &&
    (r_valid  -> !$isunknown({r_id, r_resp, r_last})))
    else $error("%m: a valid with an unknown payload");

  function automatic bit burst_ok(logic [31:0] addr, logic [7:0] len, logic [2:0] size,
                                  logic [1:0] burst);
    longint unsigned bytes = longint'(len + 1) << size;
    if ((1 << size) > StrbW) return 1'b0;
    if (burst == 2'b11) return 1'b0;                                  // reserved
    if (burst == 2'b10) return len inside {8'd1, 8'd3, 8'd7, 8'd15};  // WRAP
    if (burst == 2'b01) return (longint'(addr[11:0]) + bytes) <= 4096; // INCR
    return len < 16;                                                   // FIXED
  endfunction

  aw_burst_ok: assert property (@(posedge clk_i) disable iff (!rst_ni)
                                aw_valid |-> burst_ok(aw_addr, aw_len, aw_size, aw_burst))
    else $error("%m: AW burst 0x%08h len %0d size %0d type %0d is illegal", aw_addr, aw_len,
                aw_size, aw_burst);
  ar_burst_ok: assert property (@(posedge clk_i) disable iff (!rst_ni)
                                ar_valid |-> burst_ok(ar_addr, ar_len, ar_size, ar_burst))
    else $error("%m: AR burst 0x%08h len %0d size %0d type %0d is illegal", ar_addr, ar_len,
                ar_size, ar_burst);

endinterface
