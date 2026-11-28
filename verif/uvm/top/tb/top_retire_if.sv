// What the core of soc_top commits each cycle, rebuilt by the testbench from the pipeline
// (rv32_core has no RVFI), for the lock-step co-simulation against Spike (top_cosim, SYS-06):
//
//   ret_*   the instruction leaving WB this cycle, with its register write and its data access
//           (address and byte enables as sent, the raw word of the response or the store data);
//   trap_*  an exception taken in MEM this cycle: the instruction does not retire;
//   irq_*   an interrupt taken in MEM this cycle, with the lines the core saw (mip layout).
// In a cycle with both, ret_ is older than trap_ or irq_. RTL only.
interface top_retire_if (
  input logic clk_i,
  input logic rst_ni
);

  logic        ret_valid;
  logic [31:0] ret_pc;
  logic [4:0]  ret_rd;         // 0: no register written
  logic [31:0] ret_rd_data;
  logic        ret_mem;        // the instruction made a data access
  logic        ret_mem_we;
  logic [31:0] ret_mem_addr;   // word aligned
  logic [3:0]  ret_mem_be;
  logic [31:0] ret_mem_wdata;
  logic [31:0] ret_mem_rdata;

  logic        trap_valid;
  logic [31:0] trap_pc;
  logic        trap_fetch_fault;  // instruction access fault (error on the fetch)
  logic        trap_mem_fault;    // load or store access fault (error on the data port)

  logic        irq_take;
  logic [31:0] irq_mip;

  clocking cb @(posedge clk_i);
    default input #1step;
    input rst_ni, ret_valid, ret_pc, ret_rd, ret_rd_data, ret_mem, ret_mem_we, ret_mem_addr,
          ret_mem_be, ret_mem_wdata, ret_mem_rdata, trap_valid, trap_pc, trap_fetch_fault,
          trap_mem_fault, irq_take, irq_mip;
  endclocking

endinterface
