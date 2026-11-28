// One AXI4 burst as the monitor saw it complete: a write on its B handshake, a read on its last R
// beat. data, strb and resp hold one entry per beat (strb is all ones for a read, resp has one
// entry for a write).
typedef enum bit {
  AxiRead,
  AxiWrite
} axi_kind_e;

class axi_item extends uvm_sequence_item;

  axi_kind_e  kind;
  bit [7:0]   id;
  bit [31:0]  addr;
  bit [7:0]   len;
  bit [2:0]   size;
  bit [1:0]   burst;
  bit [127:0] data[$];
  bit [15:0]  strb[$];
  bit [1:0]   resp[$];
  time        start_time;   // the AW or AR handshake
  time        end_time;

  `uvm_object_utils(axi_item)

  function new(string name = "axi_item");
    super.new(name);
  endfunction

  // Address of beat i (AXI4 A3.4.1), for INCR and FIXED; WRAP wraps at its container.
  function bit [31:0] beat_addr(int unsigned i);
    bit [31:0] aligned = addr & ~((32'd1 << size) - 1);
    bit [31:0] bytes   = (32'd1 << size) * (len + 1);
    bit [31:0] a;
    if (i == 0 || burst == 2'b00) return addr;
    a = aligned + i * (32'd1 << size);
    if (burst == 2'b10) a = (addr & ~(bytes - 1)) | (a & (bytes - 1));
    return a;
  endfunction

  function bit error();
    foreach (resp[i]) if (resp[i] != 2'b00) return 1'b1;
    return 1'b0;
  endfunction

  function string convert2string();
    return $sformatf("%s id %0d 0x%08h len %0d size %0d burst %0d%s", kind == AxiWrite ? "W" : "R",
                     id, addr, len, size, burst, error() ? " ERR" : "");
  endfunction

endclass
