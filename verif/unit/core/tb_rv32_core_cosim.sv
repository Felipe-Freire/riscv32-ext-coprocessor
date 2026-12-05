// rv32_core running one program image, writing a retirement trace for comparison against Spike
// (scripts/utils/cmp_trace.py). Run with `make sim SW=<program>` (scripts/sim/sim.mk), on any
// simulator. Failures are $error and $fatal, so they reach the exit status (verif/README.md).
//
// One 4 MiB RAM at 0x8000_0000 serves both the instruction and the data port, with the same
// contents and the same base address as Spike's memory, so the only difference between the two
// runs is the hardware. The run ends when the program writes the HTIF tohost word (sw/common/crt0.S).
//
// Two devices on the data port drive the interrupt inputs, at the addresses the Sail and Spike
// platforms use, so that riscv-arch-test programs (verif/arch-test) can raise interrupts:
//   CLINT at 0x0200_0000: mtimecmp at +0x4000, mtime at +0xBFF8, 64 bits each. mtime counts clock
//     cycles, and irq_timer_i is high while mtime >= mtimecmp. mtimecmp resets to all ones, so a
//     program that never writes it never sees a timer interrupt. MSIP (+0) reads 0: the core has no
//     software interrupt.
//   Interrupt generator at 0x0C00_0000 (Sail's simple_interrupt_generator): a store to +4 with
//     bit 31 set sets the mip bits given in bits 30:0, with bit 31 clear it clears them; bit 11
//     (MEIP) drives irq_external_i.
// Anything else in those two windows reads 0 and ignores writes; any other address outside RAM
// answers with an access fault.
//
// Plusargs:
//   +HEX=<path>       memory image, one 32-bit word per line ($readmemh), word 0 at 0x8000_0000
//   +TOHOST=<hex>     address of the tohost word, from `nm` on the ELF
//   +TRACE=<path>     retirement trace to write (default: no trace)
//   +TIMEOUT=<n>      cycles before giving up (default 100000)
//   +GNT_WAIT=<n>     cycles a data request waits for its grant (default 0: granted at once)
//   +RSP_WAIT=<n>     cycles between the grant and the response (default 0: the next cycle)
//   +WAIT_SEED=<n>    nonzero: pseudo-random waits up to those two maxima, from this seed
//
// Wait states stress the freeze path of the core (EX waiting for a grant, MEM waiting for a
// response) and change nothing the reference can see: Spike has no notion of cycles, so the
// retirement trace must come out identical whatever the memory does.
//
// Trace format, one line per retired instruction: `<pc> <instr> <rd> <rd_value>`, all hex, with
// rd = 0 when the instruction writes no register. It comes from the RVFI port of the core
// (rtl/core/rv32_rvfi.sv, compiled with `define RVFI), which trails the commit by one
// instruction; trapping instructions are left out, as Spike's commit log leaves them out. The
// instruction word is the one RVFI reports, and a word that differs from the program image at that
// PC is an error: it would mean the trace port lost track of the pipeline.
module tb_rv32_core_cosim;
  import rv32_pkg::*;

  localparam logic [XLEN-1:0] RamBase  = 32'h8000_0000;
  // 4 MiB. The programs in sw/tests need a few KiB, but an architectural test carries a 128 KiB
  // stack and a signature area, and the image is sparse anyway.
  localparam int              RamWords = 1024 * 1024;
  localparam logic [XLEN-1:0] RamEnd   = RamBase + 4 * RamWords;

  localparam logic [XLEN-1:0] ClintBase    = 32'h0200_0000;
  localparam logic [XLEN-1:0] ClintEnd     = 32'h020C_0000;
  localparam logic [XLEN-1:0] MtimecmpAddr = ClintBase + 32'h4000;
  localparam logic [XLEN-1:0] MtimeAddr    = ClintBase + 32'hBFF8;
  localparam logic [XLEN-1:0] SigBase      = 32'h0C00_0000;
  localparam logic [XLEN-1:0] SigEnd       = SigBase + 32'h20;

  logic        clk = 1'b0, rst_n = 1'b0;
  logic        instr_req, instr_err;
  logic [31:0] instr_addr, instr_rdata;
  logic        data_req, data_gnt, data_we, data_rvalid, data_err;
  logic [31:0] data_addr, data_wdata, data_rdata;
  logic [3:0]  data_be;
  logic        rvfi_valid, rvfi_trap;
  logic [31:0] rvfi_insn, rvfi_rd_wdata, rvfi_pc_rdata;
  logic [4:0]  rvfi_rd_addr;
  logic        irq_timer, irq_external;

  always #5 clk = ~clk;

  rv32_core #(
    .BootAddr(RamBase)
  ) dut (
    .clk_i         (clk),
    .rst_ni        (rst_n),
    .instr_req_o   (instr_req),
    .instr_addr_o  (instr_addr),
    .instr_rdata_i (instr_rdata),
    .instr_err_i   (instr_err),
    .data_req_o    (data_req),
    .data_gnt_i    (data_gnt),
    .data_addr_o   (data_addr),
    .data_we_o     (data_we),
    .data_be_o     (data_be),
    .data_wdata_o  (data_wdata),
    .data_rvalid_i (data_rvalid),
    .data_rdata_i  (data_rdata),
    .data_err_i    (data_err),
    .irq_timer_i   (irq_timer),
    .irq_external_i(irq_external),
    .rvfi_valid    (rvfi_valid),
    .rvfi_order    (),
    .rvfi_insn     (rvfi_insn),
    .rvfi_trap     (rvfi_trap),
    .rvfi_halt     (),
    .rvfi_intr     (),
    .rvfi_mode     (),
    .rvfi_ixl      (),
    .rvfi_rd_addr  (rvfi_rd_addr),
    .rvfi_rd_wdata (rvfi_rd_wdata),
    .rvfi_pc_rdata (rvfi_pc_rdata),
    .rvfi_pc_wdata (),
    .rvfi_mem_addr (),
    .rvfi_mem_rmask(),
    .rvfi_mem_wmask(),
    .rvfi_mem_rdata(),
    .rvfi_mem_wdata(),
    .rvfi_ext_mip  (),
    .rvfi_ext_fetch_fault(),
    .rvfi_ext_mem_fault()
  );

  // ---- Memory, shared by both ports

  logic [31:0] ram [RamWords];

  function automatic logic in_ram(logic [XLEN-1:0] addr);
    return (addr >= RamBase) && (addr < RamEnd);
  endfunction

  function automatic logic in_dev(logic [XLEN-1:0] addr);
    return ((addr >= ClintBase) && (addr < ClintEnd)) || ((addr >= SigBase) && (addr < SigEnd));
  endfunction

  function automatic int unsigned word_of(logic [XLEN-1:0] addr);
    return (addr - RamBase) >> 2;
  endfunction

  // Word indices as plain signals: a function call in the index of a non-blocking assignment
  // upsets Verilator.
  logic [31:0] instr_word, data_word;

  assign instr_word = (instr_addr - RamBase) >> 2;
  assign data_word  = (data_addr  - RamBase) >> 2;

  // Instruction port: data one cycle after the request, held while the request is low.
  always_ff @(posedge clk) begin : imem
    if (instr_req) begin
      instr_err   <= !in_ram(instr_addr);
      instr_rdata <= in_ram(instr_addr) ? ram[instr_word[$clog2(RamWords)-1:0]] : '0;
    end
  end

  // Data port (OBI), with the grant and the response each delayed by 0..n cycles. One access is
  // outstanding at a time, and a new one may be granted in the cycle the previous response lands.
  logic        pending_q, rsp_now, grant_ok, rsp_err_q;
  logic [31:0] rsp_data_q, lfsr_q;
  int unsigned gnt_cnt_q, rsp_cnt_q;
  int          gnt_wait_max, rsp_wait_max, wait_seed;
  logic        tohost_valid;
  logic [31:0] tohost, tohost_addr;

  // Interrupt devices, see the header.
  logic [63:0] mtime_q, mtimecmp_q;
  logic [30:0] sig_pending_q;
  logic [31:0] dev_rdata, be_mask;

  assign irq_timer    = (mtime_q >= mtimecmp_q);
  assign irq_external = sig_pending_q[11];

  for (genvar b = 0; b < 4; b++) begin : g_be_mask
    assign be_mask[8*b +: 8] = {8{data_be[b]}};
  end

  always_comb begin
    unique case (data_addr & ~32'h3)
      MtimecmpAddr:     dev_rdata = mtimecmp_q[31:0];
      MtimecmpAddr + 4: dev_rdata = mtimecmp_q[63:32];
      MtimeAddr:        dev_rdata = mtime_q[31:0];
      MtimeAddr + 4:    dev_rdata = mtime_q[63:32];
      SigBase + 4:      dev_rdata = {1'b0, sig_pending_q};
      default:          dev_rdata = '0;
    endcase
  end

  // Fixed waits count the cycles; random waits ask the LFSR, which advances every cycle.
  assign grant_ok    = (wait_seed == 0) ? (gnt_cnt_q >= unsigned'(gnt_wait_max))
                                        : ((lfsr_q % unsigned'(gnt_wait_max + 1)) == 0);
  assign rsp_now     = pending_q & (rsp_cnt_q == 0);
  assign data_gnt    = data_req & grant_ok & (~pending_q | rsp_now);
  assign data_rvalid = rsp_now;
  assign data_err    = rsp_err_q;
  assign data_rdata  = rsp_now ? rsp_data_q : 32'hDEAD_BEEF;       // valid only with rvalid

  function automatic int unsigned draw(int max_wait);
    if (max_wait <= 0) return 0;
    if (wait_seed == 0) return unsigned'(max_wait);
    return (lfsr_q >> 8) % unsigned'(max_wait + 1);
  endfunction

  // Plain always, not always_ff: lfsr_q is seeded from a plusarg in the initial block below.
  always @(posedge clk or negedge rst_n) begin : dmem
    if (!rst_n) begin
      pending_q    <= 1'b0;
      rsp_err_q    <= 1'b0;
      gnt_cnt_q    <= 0;
      rsp_cnt_q    <= 0;
      tohost_valid <= 1'b0;
      mtime_q       <= '0;
      mtimecmp_q    <= '1;
      sig_pending_q <= '0;
    end else begin
      lfsr_q    <= {lfsr_q[30:0], lfsr_q[31] ^ lfsr_q[21] ^ lfsr_q[1] ^ lfsr_q[0]};
      mtime_q   <= mtime_q + 1;
      gnt_cnt_q <= (data_req && !data_gnt) ? gnt_cnt_q + 1 : 0;

      if (rsp_now)        pending_q <= 1'b0;
      else if (pending_q) rsp_cnt_q <= rsp_cnt_q - 1;

      if (data_req && data_gnt) begin
        pending_q <= 1'b1;
        rsp_cnt_q <= draw(rsp_wait_max);
        rsp_err_q <= ~in_ram(data_addr) & ~in_dev(data_addr);
        if (in_dev(data_addr)) begin
          rsp_data_q <= dev_rdata;
          if (data_we) begin
            unique case (data_addr & ~32'h3)
              MtimecmpAddr:     mtimecmp_q[31:0]  <= (mtimecmp_q[31:0]  & ~be_mask) | (data_wdata & be_mask);
              MtimecmpAddr + 4: mtimecmp_q[63:32] <= (mtimecmp_q[63:32] & ~be_mask) | (data_wdata & be_mask);
              MtimeAddr:        mtime_q[31:0]     <= (mtime_q[31:0]     & ~be_mask) | (data_wdata & be_mask);
              MtimeAddr + 4:    mtime_q[63:32]    <= (mtime_q[63:32]    & ~be_mask) | (data_wdata & be_mask);
              SigBase + 4:      sig_pending_q     <= data_wdata[31] ? (sig_pending_q | data_wdata[30:0])
                                                                    : (sig_pending_q & ~data_wdata[30:0]);
              default: ;
            endcase
          end
        end else if (in_ram(data_addr)) begin
          rsp_data_q <= ram[data_word[$clog2(RamWords)-1:0]];
          if (data_we) begin
            for (int b = 0; b < 4; b++) begin
              if (data_be[b]) ram[data_word[$clog2(RamWords)-1:0]][8*b +: 8] <= data_wdata[8*b +: 8];
            end
            // HTIF: the program ends the run by writing (exit code << 1) | 1 here.
            if (data_addr == tohost_addr && data_wdata != 32'd0) begin
              tohost       <= data_wdata;
              tohost_valid <= 1'b1;
            end
          end
        end
      end
    end
  end

  // OBI: a request stays, unchanged, until it is granted.
  int obi_errors = 0;

  always @(posedge clk) begin : obi_check
    if (rst_n && data_req && !data_gnt) begin
      logic [31:0] addr;
      logic        we;
      addr = data_addr;
      we   = data_we;
      @(negedge clk);
      if (!data_req || data_addr !== addr || data_we !== we) begin
        obi_errors++;
        $error("data request dropped or changed before its grant at %0t", $time);
      end
    end
  end

  // ---- Retirement trace

  int trace_fd = 0;
  int retired  = 0;
  int rvfi_errors = 0;

  // Plain always, not always_ff: retired is also read and initialised outside this block.
  always @(posedge clk) begin : trace
    logic [31:0] image_word;
    if (rst_n && rvfi_valid && !rvfi_trap) begin
      retired++;
      image_word = in_ram(rvfi_pc_rdata) ? ram[word_of(rvfi_pc_rdata)] : 32'h0;
      if (rvfi_insn !== image_word) begin
        rvfi_errors++;
        $error("RVFI insn %08h at pc %08h, the image holds %08h", rvfi_insn, rvfi_pc_rdata,
               image_word);
      end
      if (trace_fd != 0) begin
        $fdisplay(trace_fd, "%08h %08h %0d %08h", rvfi_pc_rdata, rvfi_insn, rvfi_rd_addr,
                  rvfi_rd_wdata);
      end
    end
  end

  // ---- Run

  initial begin
    string image, trace_path;
    int    timeout, cycles;

    if (!$value$plusargs("HEX=%s", image)) begin
      $fatal(1, "no +HEX=<image> given");
    end
    if (!$value$plusargs("TOHOST=%h", tohost_addr)) begin
      $fatal(1, "no +TOHOST=<address> given");
    end
    if (!$value$plusargs("TIMEOUT=%d", timeout)) timeout = 100000;
    if (!$value$plusargs("GNT_WAIT=%d", gnt_wait_max))  gnt_wait_max = 0;
    if (!$value$plusargs("RSP_WAIT=%d", rsp_wait_max))  rsp_wait_max = 0;
    if (!$value$plusargs("WAIT_SEED=%d", wait_seed))    wait_seed    = 0;
    lfsr_q = (wait_seed == 0) ? 32'h1 : (wait_seed | 32'h1);   // never all zeroes

    ram = '{default: '0};   // past the program: illegal instruction, not X
    $readmemh(image, ram);

    if ($value$plusargs("TRACE=%s", trace_path)) begin
      trace_fd = $fopen(trace_path, "w");
      if (trace_fd == 0) begin
        $fatal(1, "cannot write %s", trace_path);
      end
    end

    repeat (4) @(negedge clk);
    rst_n = 1'b1;
    for (cycles = 0; cycles < timeout && !tohost_valid; cycles++) @(negedge clk);

    if (trace_fd != 0) $fclose(trace_fd);

    if (!tohost_valid) begin
      $fatal(1, "timeout after %0d cycles, %0d instructions retired", cycles, retired);
    end else if (tohost != 32'd1) begin
      $fatal(1, "program exited with code %0d (tohost 0x%08h)", tohost >> 1, tohost);
    end else if (obi_errors != 0) begin
      $fatal(1, "%0d OBI protocol errors", obi_errors);
    end else if (rvfi_errors != 0) begin
      $fatal(1, "%0d RVFI instruction words differ from the image", rvfi_errors);
    end else begin
      $display("PASS: program exited with code 0, %0d instructions retired in %0d cycles",
               retired, cycles);
    end
    $finish;
  end

endmodule
