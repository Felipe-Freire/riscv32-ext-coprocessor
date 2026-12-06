// One OBI access. In active mode, the responder sequence randomizes gnt_delay, rsp_delay and err
// to control how memory answers and the driver fills in the request and response. obi_monitor
// publishes completed accesses with both delay conventions (gnt_wait/gnt_delay, rsp_wait from gnt
// to rvalid and rsp_delay = rsp_wait - 1 beyond the first cycle) and both err and rsp_err.
class obi_item extends uvm_sequence_item;

  // Request
  bit [31:0]        addr;
  bit               we;
  bit [3:0]         be;
  bit [31:0]        wdata;

  // Response timing / error injection (randomized by obi_rsp_seq; also populated by obi_monitor)
  rand int unsigned gnt_delay;   // cycles the request waits for its grant
  rand int unsigned rsp_delay;   // extra cycles between grant and response, beyond the first
  rand bit          err;         // injected fault (active) or observed error (monitor)

  // Response, as observed
  bit [31:0]        rdata;
  bit               rsp_err;
  int unsigned      gnt_wait;    // cycles req was up before gnt
  int unsigned      rsp_wait;    // cycles from gnt to rvalid (1 = next cycle)
  time              req_time;    // the gnt handshake

  constraint c_default {
    soft gnt_delay == 0;
    soft rsp_delay == 0;
    soft err       == 0;
  }

  `uvm_object_utils_begin(obi_item)
    `uvm_field_int(addr,      UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(we,        UVM_ALL_ON)
    `uvm_field_int(be,        UVM_ALL_ON | UVM_BIN)
    `uvm_field_int(wdata,     UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(gnt_delay, UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(rsp_delay, UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(err,       UVM_ALL_ON)
    `uvm_field_int(rdata,     UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(rsp_err,   UVM_ALL_ON)
    `uvm_field_int(gnt_wait,  UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(rsp_wait,  UVM_ALL_ON | UVM_DEC)
  `uvm_object_utils_end

  function new(string name = "obi_item");
    super.new(name);
  endfunction

  // Bytes of the access: 1, 2 or 4, from the byte enables.
  function int unsigned size();
    return $countones(be);
  endfunction

  function string convert2string();
    return $sformatf("%s 0x%08h be %4b %s0x%08h%s", we ? "W" : "R", addr, be, we ? "" : "-> ",
                     we ? wdata : rdata, (err || rsp_err) ? " ERR" : "");
  endfunction

endclass
