// One RVFI record: an instruction that retired, or trapped (trap), as the core reports it.

class rvfi_item extends uvm_sequence_item;

  bit [63:0] order;
  bit [31:0] insn;
  bit        trap;
  bit        intr;
  bit [1:0]  mode;
  bit [4:0]  rd_addr;
  bit [31:0] rd_wdata;
  bit [31:0] pc_rdata;
  bit [31:0] pc_wdata;
  bit [31:0] mem_addr;
  bit [3:0]  mem_rmask;
  bit [3:0]  mem_wmask;
  bit [31:0] mem_rdata;
  bit [31:0] mem_wdata;
  bit [31:0] ext_mip;
  bit        ext_fetch_fault;
  bit        ext_mem_fault;
  longint unsigned cycle;          // clock cycle of the record, counted from reset

  `uvm_object_utils(rvfi_item)

  function new(string name = "rvfi_item");
    super.new(name);
  endfunction

  function string convert2string();
    string s;
    s = $sformatf("#%0d pc %08h insn %08h", order, pc_rdata, insn);
    if (intr)             s = {s, " intr"};
    if (trap)             s = {s, " TRAP"};
    if (ext_fetch_fault)  s = {s, " fetch-fault"};
    if (ext_mem_fault)    s = {s, " mem-fault"};
    if (!trap)            s = {s, $sformatf(" -> %08h", pc_wdata)};
    if (rd_addr != 0)     s = {s, $sformatf(" x%0d=%08h", rd_addr, rd_wdata)};
    if (mem_rmask != 0)   s = {s, $sformatf(" ld[%08h/%04b]=%08h", mem_addr, mem_rmask, mem_rdata)};
    if (mem_wmask != 0)   s = {s, $sformatf(" st[%08h/%04b]=%08h", mem_addr, mem_wmask, mem_wdata)};
    if (ext_mip != 0)     s = {s, $sformatf(" mip %03h", ext_mip)};
    return s;
  endfunction

endclass
