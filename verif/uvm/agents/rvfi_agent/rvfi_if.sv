// RVFI port of rv32_core (NRET = 1, XLEN = 32) and its rvfi_ext_* signals: rtl/core/rv32_rvfi.sv.

interface rvfi_if (
  input logic clk_i,
  input logic rst_ni
);

  logic        valid;
  logic [63:0] order;
  logic [31:0] insn;
  logic        trap;
  logic        halt;
  logic        intr;
  logic [1:0]  mode;
  logic [1:0]  ixl;
  logic [4:0]  rd_addr;
  logic [31:0] rd_wdata;
  logic [31:0] pc_rdata;
  logic [31:0] pc_wdata;
  logic [31:0] mem_addr;
  logic [3:0]  mem_rmask;
  logic [3:0]  mem_wmask;
  logic [31:0] mem_rdata;
  logic [31:0] mem_wdata;
  logic [31:0] ext_mip;
  logic        ext_fetch_fault;
  logic        ext_mem_fault;

  clocking mon_cb @(posedge clk_i);
    default input #1step;
    input valid, order, insn, trap, halt, intr, mode, ixl, rd_addr, rd_wdata, pc_rdata, pc_wdata,
          mem_addr, mem_rmask, mem_wmask, mem_rdata, mem_wdata, ext_mip, ext_fetch_fault,
          ext_mem_fault;
  endclocking

  a_known : assert property (
    @(posedge clk_i) disable iff (!rst_ni)
    valid |-> !$isunknown({order, insn, trap, intr, rd_addr, rd_wdata, pc_rdata, pc_wdata,
                           mem_rmask, mem_wmask, ext_mip, ext_fetch_fault, ext_mem_fault})
  ) else $error("RVFI: X or Z in a record");

endinterface
