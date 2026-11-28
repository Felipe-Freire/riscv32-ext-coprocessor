// One OBI access, published by obi_monitor when its response arrives: the request as granted, the
// response, and the cycles it waited for gnt and for rvalid.
class obi_item extends uvm_sequence_item;

  bit [31:0]   addr;
  bit          we;
  bit [3:0]    be;
  bit [31:0]   wdata;
  bit [31:0]   rdata;
  bit          err;
  int unsigned gnt_wait;   // cycles req was up before gnt
  int unsigned rsp_wait;   // cycles from gnt to rvalid
  time         req_time;   // the gnt handshake

  `uvm_object_utils(obi_item)

  function new(string name = "obi_item");
    super.new(name);
  endfunction

  // Bytes of the access: 1, 2 or 4, from the byte enables.
  function int unsigned size();
    return $countones(be);
  endfunction

  function string convert2string();
    return $sformatf("%s 0x%08h be %4b %s0x%08h%s", we ? "W" : "R", addr, be, we ? "" : "-> ",
                     we ? wdata : rdata, err ? " ERR" : "");
  endfunction

endclass
