// One OBI access. The responder sequence randomizes how the memory answers (the delays and an
// injected error); the driver fills in the request; the monitor reports all of it as observed.

class obi_item extends uvm_sequence_item;

  // Request, from the core
  bit [31:0]        addr;
  bit               we;
  bit [3:0]         be;
  bit [31:0]        wdata;

  // Response timing, chosen by the sequence
  rand int unsigned gnt_delay;   // cycles the request waits for its grant
  rand int unsigned rsp_delay;   // cycles between the grant and the response, beyond the first
  rand bit          err;         // answer with an access fault

  // Response, as observed
  bit [31:0]        rdata;
  bit               rsp_err;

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
  `uvm_object_utils_end

  function new(string name = "obi_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("%s %08h be %04b %s%08h gnt+%0d rsp+%0d%s", we ? "W" : "R", addr, be,
                     we ? "wdata " : "rdata ", we ? wdata : rdata, gnt_delay, rsp_delay,
                     rsp_err ? " ERR" : "");
  endfunction

endclass
