// RVFI tracer: reports every instruction that leaves MEM, in program order, on the RISC-V Formal
// Interface (riscv-formal, NRET = 1). Simulation only: rv32_core instantiates it under `ifdef RVFI`,
// and the UVM environment of the core (verif/uvm/core) and tb_rv32_core_cosim read it.
//
// MEM is the commit point. An instruction leaves MEM in one of three ways:
//   * it retires: one record, with its register write and its data access;
//   * it traps (exception): one record with rvfi_trap set and no side effects;
//   * an interrupt replaces it: no record, since it did not execute. It becomes mepc, and the next
//     record, the first instruction of the handler, has rvfi_intr set.
// The first instruction of a handler also has rvfi_intr set after an exception.
//
// rvfi_pc_wdata is the PC of the next instruction in program order, known only once that one
// reaches its own commit decision (the target of a branch, a jump or MRET, or the PC an interrupt
// takes as mepc). Every record is therefore held until the next instruction leaves MEM, and the
// outputs trail the commit by one instruction. The last instruction of a run stays unreported.
//
// The pipeline does not carry the instruction word or the store data, so this module shadows them
// with registers that have the same enables as ID/EX and EX/MEM: the !freeze of their payload.
//
// Not provided: rvfi_rs1_* / rvfi_rs2_* (the checker in verif/models/riscv does not need them) and
// the CSR extension. Extra signals, as Ibex names them:
//   rvfi_ext_mip          mip (MTIP, MEIP) when the instruction left MEM, or for a record with
//                         rvfi_intr after an interrupt, when that interrupt was taken
//   rvfi_ext_fetch_fault  the trap is an instruction access fault (instr_err_i)
//   rvfi_ext_mem_fault    the trap is a load or store access fault (data_err_i)
module rv32_rvfi
  import rv32_pkg::*;
(
  input  logic            clk_i,
  input  logic            rst_ni,

  // Pipeline
  input  logic            freeze_i,
  input  logic            mem_wait_i,
  input  logic [31:0]     ifid_instr_i,
  input  logic            exmem_valid_i,
  input  exmem_t          exmem_i,

  // Data port
  input  logic [XLEN-1:0] data_addr_i,
  input  logic [3:0]      data_be_i,
  input  logic [XLEN-1:0] data_wdata_i,
  input  logic            data_rvalid_i,
  input  logic            data_err_i,

  // Commit decision of MEM (rv32_mem_stage)
  input  logic            kill_i,
  input  logic            irq_i,
  input  logic [XLEN-1:0] mip_i,
  input  logic [XLEN-1:0] wb_data_i,
  input  logic [XLEN-1:0] rsp_data_i,

  // RVFI
  output logic            rvfi_valid_o,
  output logic [63:0]     rvfi_order_o,
  output logic [31:0]     rvfi_insn_o,
  output logic            rvfi_trap_o,
  output logic            rvfi_halt_o,
  output logic            rvfi_intr_o,
  output logic [1:0]      rvfi_mode_o,
  output logic [1:0]      rvfi_ixl_o,
  output logic [4:0]      rvfi_rd_addr_o,
  output logic [XLEN-1:0] rvfi_rd_wdata_o,
  output logic [XLEN-1:0] rvfi_pc_rdata_o,
  output logic [XLEN-1:0] rvfi_pc_wdata_o,
  output logic [XLEN-1:0] rvfi_mem_addr_o,
  output logic [3:0]      rvfi_mem_rmask_o,
  output logic [3:0]      rvfi_mem_wmask_o,
  output logic [XLEN-1:0] rvfi_mem_rdata_o,
  output logic [XLEN-1:0] rvfi_mem_wdata_o,
  output logic [XLEN-1:0] rvfi_ext_mip_o,
  output logic            rvfi_ext_fetch_fault_o,
  output logic            rvfi_ext_mem_fault_o
);

  typedef struct packed {
    logic [31:0]     insn;
    logic [XLEN-1:0] pc;
    logic            trap;
    logic            intr;
    logic [4:0]      rd_addr;
    logic [XLEN-1:0] rd_wdata;
    logic [XLEN-1:0] mem_addr;
    logic [3:0]      mem_rmask;
    logic [3:0]      mem_wmask;
    logic [XLEN-1:0] mem_rdata;
    logic [XLEN-1:0] mem_wdata;
    logic [XLEN-1:0] mip;
    logic            fetch_fault;
    logic            mem_fault;
  } record_t;

  // ---- Shadow of the pipeline payload ---------------------------------------------------------

  logic [31:0]     ex_insn_q, mem_insn_q;
  logic [XLEN-1:0] mem_addr_q, mem_wdata_q;
  logic [3:0]      mem_be_q;

  always_ff @(posedge clk_i) begin : shadow_regs
    if (!freeze_i) begin
      ex_insn_q   <= ifid_instr_i;    // ID/EX
      mem_insn_q  <= ex_insn_q;       // EX/MEM
      mem_addr_q  <= data_addr_i;     // EX/MEM: the request EX sent, if exmem_i.req
      mem_be_q    <= data_be_i;
      mem_wdata_q <= data_wdata_i;
    end
  end

  // ---- Commit decision ------------------------------------------------------------------------

  // A kill implies no freeze: it needs the response (no mem_wait) and drops the EX request.
  logic    commit, irq_entry_q, intr_q;
  logic [XLEN-1:0] irq_mip_q;
  record_t rec;

  assign commit = exmem_valid_i & ~mem_wait_i & ~freeze_i;

  always_comb begin : record
    rec             = '0;
    rec.insn        = mem_insn_q;
    rec.pc          = {exmem_i.pc, 2'b00};
    rec.intr        = intr_q;
    rec.mip         = irq_entry_q ? irq_mip_q : mip_i;
    if (kill_i) begin
      rec.trap        = 1'b1;
      rec.fetch_fault = exmem_i.exc & (exmem_i.exc_cause == EXC_INSTR_ACCESS_FAULT);
      rec.mem_fault   = exmem_i.req & data_rvalid_i & data_err_i;
    end else begin
      rec.rd_addr     = exmem_i.rd_we ? exmem_i.rd : 5'd0;   // rd_we is 0 for x0
      rec.rd_wdata    = exmem_i.rd_we ? wb_data_i  : '0;
      if (exmem_i.req) begin
        rec.mem_addr  = {mem_addr_q[XLEN-1:2], 2'b00};       // byte lanes of the bus word
        rec.mem_rmask = exmem_i.mem_we ? 4'b0000 : mem_be_q;
        rec.mem_wmask = exmem_i.mem_we ? mem_be_q : 4'b0000;
        rec.mem_rdata = exmem_i.mem_we ? '0 : rsp_data_i;
        rec.mem_wdata = exmem_i.mem_we ? mem_wdata_q : '0;
      end
    end
  end

  // ---- Records, one instruction late ----------------------------------------------------------

  logic            pend_valid_q, out_valid_q;
  record_t         pend_q, out_q;
  logic [XLEN-1:0] out_next_pc_q;
  logic [63:0]     order_q, out_order_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin : records
    if (!rst_ni) begin
      pend_valid_q <= 1'b0;
      out_valid_q  <= 1'b0;
      intr_q       <= 1'b0;
      irq_entry_q  <= 1'b0;
      order_q      <= '0;
    end else begin
      out_valid_q <= 1'b0;
      if (commit) begin
        // This instruction is the successor of the pending one, whatever happens to it.
        if (pend_valid_q) begin
          out_valid_q   <= 1'b1;
          out_q         <= pend_q;
          out_next_pc_q <= rec.pc;
          out_order_q   <= order_q;
          order_q       <= order_q + 1'b1;
        end
        if (kill_i && irq_i) begin
          pend_valid_q <= 1'b0;
          intr_q       <= 1'b1;
          irq_entry_q  <= 1'b1;
          irq_mip_q    <= mip_i;
        end else begin
          pend_valid_q <= 1'b1;
          pend_q       <= rec;
          intr_q       <= kill_i;
          irq_entry_q  <= 1'b0;
        end
      end
    end
  end

  assign rvfi_valid_o           = out_valid_q;
  assign rvfi_order_o           = out_order_q;
  assign rvfi_insn_o            = out_q.insn;
  assign rvfi_trap_o            = out_q.trap;
  assign rvfi_halt_o            = 1'b0;
  assign rvfi_intr_o            = out_q.intr;
  assign rvfi_mode_o            = PRIV_LVL_M;
  assign rvfi_ixl_o             = 2'd1;            // XLEN 32
  assign rvfi_rd_addr_o         = out_q.rd_addr;
  assign rvfi_rd_wdata_o        = out_q.rd_wdata;
  assign rvfi_pc_rdata_o        = out_q.pc;
  assign rvfi_pc_wdata_o        = out_next_pc_q;
  assign rvfi_mem_addr_o        = out_q.mem_addr;
  assign rvfi_mem_rmask_o       = out_q.mem_rmask;
  assign rvfi_mem_wmask_o       = out_q.mem_wmask;
  assign rvfi_mem_rdata_o       = out_q.mem_rdata;
  assign rvfi_mem_wdata_o       = out_q.mem_wdata;
  assign rvfi_ext_mip_o         = out_q.mip;
  assign rvfi_ext_fetch_fault_o = out_q.fetch_fault;
  assign rvfi_ext_mem_fault_o   = out_q.mem_fault;

endmodule
