// Functional coverage of the core, from what it retired (RVFI) and what it did on the data port
// (OBI).
//
//   cg_instr   every RV32I + Zicsr instruction retired
//   cg_branch  every branch taken and not taken
//   cg_hazard  a register read right after it was written, 1, 2 and 3 instructions apart, for each
//              kind of producer (ALU, load, CSR, link) and consumer (ALU, branch, JALR, load or
//              store address, store data, CSR): the forwarding and load-use paths
//   cg_csr     each implemented CSR with each access type
//   cg_trap    each cause of trap, told apart from the instruction and the rvfi_ext flags
//   cg_irq     each interrupt line taken, and the kind of instruction the handler interrupted
//   cg_obi     data accesses by size and offset, grant and response delays, error responses
//
// Xcelium collects covergroups only with coverage enabled (make sim COV=1); without it the report
// line shows 0%.

`uvm_analysis_imp_decl(_rvfi)
`uvm_analysis_imp_decl(_obi)

class core_coverage extends uvm_component;

  typedef enum { T_ECALL, T_EBREAK, T_ILLEGAL, T_FETCH_FAULT, T_LOAD_FAULT, T_STORE_FAULT,
                 T_MISALIGNED } trap_e;
  typedef enum { K_ALU, K_LOAD, K_STORE, K_BRANCH, K_JUMP, K_CSR, K_SYSTEM } kind_e;
  typedef enum { S_BYTE, S_HALF, S_WORD } size_e;

  uvm_analysis_imp_rvfi #(rvfi_item, core_coverage) rvfi_imp;
  uvm_analysis_imp_obi  #(obi_item,  core_coverage) obi_imp;

  // Sampled values
  instr_e      op;
  bit          taken;
  trap_e       trap_kind;
  bit [1:0]    irq_lines;
  kind_e       irq_prev;
  bit [11:0]   csr_addr;
  bit          obi_we, obi_err;
  size_e       obi_size;
  bit [1:0]    obi_offset;
  int unsigned obi_gnt, obi_rsp;

  // Last three retired instructions, newest first, for the hazards
  protected instr_e   hist_op[$];
  protected bit [4:0] hist_rd[$];
  protected rvfi_item prev;

  covergroup cg_instr;
    cp_op: coverpoint op { ignore_bins illegal = {I_ILLEGAL}; }
  endgroup

  covergroup cg_branch;
    cp_op:    coverpoint op { bins b[] = {I_BEQ, I_BNE, I_BLT, I_BGE, I_BLTU, I_BGEU}; }
    cp_taken: coverpoint taken;
    x_op_taken: cross cp_op, cp_taken;
  endgroup

  covergroup cg_hazard with function sample(producer_e p, consumer_e c, int unsigned distance);
    cp_prod: coverpoint p { ignore_bins none = {P_NONE}; }
    cp_cons: coverpoint c;
    cp_dist: coverpoint distance { bins d[] = {1, 2, 3}; }
    x_hazard: cross cp_prod, cp_cons, cp_dist;
  endgroup

  covergroup cg_csr;
    cp_addr: coverpoint csr_addr {
      bins mstatus = {12'h300}; bins misa = {12'h301}; bins mie = {12'h304};
      bins mtvec = {12'h305}; bins mstatush = {12'h310};
      bins mhpmevent = {[12'h323:12'h33F]};
      bins mscratch = {12'h340}; bins mepc = {12'h341};
      bins mcause = {12'h342}; bins mtval = {12'h343}; bins mip = {12'h344};
      bins mcycle = {12'hB00}; bins minstret = {12'hB02};
      bins mhpmcounter = {[12'hB03:12'hB1F]};
      bins mcycleh = {12'hB80}; bins minstreth = {12'hB82};
      bins mhpmcounterh = {[12'hB83:12'hB9F]};
      bins mvendorid = {12'hF11}; bins marchid = {12'hF12};
      bins mimpid = {12'hF13}; bins mhartid = {12'hF14}; bins mconfigptr = {12'hF15};
    }
    cp_op: coverpoint op { bins c[] = {I_CSRRW, I_CSRRS, I_CSRRC, I_CSRRWI, I_CSRRSI, I_CSRRCI}; }
    x_addr_op: cross cp_addr, cp_op {
      // Writes to the read-only ones trap; only reads (CSRRS/C with x0) retire.
      ignore_bins ro_write = binsof(cp_addr) intersect {12'hF11, 12'hF12, 12'hF13, 12'hF14, 12'hF15} &&
                             binsof(cp_op) intersect {I_CSRRW, I_CSRRWI};
    }
  endgroup

  covergroup cg_trap;
    cp_kind: coverpoint trap_kind;
  endgroup

  covergroup cg_irq;
    cp_lines: coverpoint irq_lines {
      bins timer = {2'b01}; bins external = {2'b10}; bins both = {2'b11};
    }
    cp_prev: coverpoint irq_prev;
  endgroup

  covergroup cg_obi;
    cp_we:     coverpoint obi_we;
    cp_size:   coverpoint obi_size;
    cp_offset: coverpoint obi_offset;
    cp_gnt:    coverpoint obi_gnt { bins none = {0}; bins one = {1}; bins few = {[2:3]};
                                    bins many = {[4:$]}; }
    cp_rsp:    coverpoint obi_rsp { bins none = {0}; bins one = {1}; bins few = {[2:3]};
                                    bins many = {[4:$]}; }
    cp_err:    coverpoint obi_err;
    x_access: cross cp_we, cp_size, cp_offset {
      ignore_bins half_odd = binsof(cp_size) intersect {S_HALF} && binsof(cp_offset) intersect {1, 3};
      ignore_bins word_off = binsof(cp_size) intersect {S_WORD} && binsof(cp_offset) intersect {[1:3]};
    }
    x_we_gnt: cross cp_we, cp_gnt;
    x_we_rsp: cross cp_we, cp_rsp;
    x_we_err: cross cp_we, cp_err;
  endgroup

  `uvm_component_utils(core_coverage)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    rvfi_imp  = new("rvfi_imp", this);
    obi_imp   = new("obi_imp", this);
    cg_instr  = new();
    cg_branch = new();
    cg_hazard = new();
    cg_csr    = new();
    cg_trap   = new();
    cg_irq    = new();
    cg_obi    = new();
  endfunction

  static function kind_e kind_of(instr_e op);
    if (is_load(op))   return K_LOAD;
    if (is_store(op))  return K_STORE;
    if (is_branch(op)) return K_BRANCH;
    if (op inside {I_JAL, I_JALR}) return K_JUMP;
    if (producer(op) == P_CSR)     return K_CSR;
    if (op inside {I_FENCE, I_ECALL, I_EBREAK, I_MRET, I_WFI, I_ILLEGAL}) return K_SYSTEM;
    return K_ALU;
  endfunction

  function void write_rvfi(rvfi_item t);
    op = decode(t.insn);

    // An interrupt entry: the record before it is the last instruction the handler interrupted.
    if (t.intr && prev != null && !prev.trap) begin
      irq_lines = {t.ext_mip[11], t.ext_mip[7]};
      irq_prev  = kind_of(decode(prev.insn));
      cg_irq.sample();
    end
    prev = t;

    if (t.trap) begin
      if (t.ext_fetch_fault)                   trap_kind = T_FETCH_FAULT;
      else if (t.ext_mem_fault && is_load(op)) trap_kind = T_LOAD_FAULT;
      else if (t.ext_mem_fault)                trap_kind = T_STORE_FAULT;
      else if (op == I_ECALL) begin
        trap_kind = T_ECALL;
        cg_instr.sample();   // ECALL always traps, so sample before early return
      end else if (op == I_EBREAK) begin
        trap_kind = T_EBREAK;
        cg_instr.sample();   // EBREAK always traps, so sample before early return
      end else if (op == I_ILLEGAL || producer(op) == P_CSR) trap_kind = T_ILLEGAL;
      else                                     trap_kind = T_MISALIGNED;
      cg_trap.sample();
      hist_op.delete();   // the pipeline restarts at the handler
      hist_rd.delete();
      return;
    end
    if (t.intr) begin
      hist_op.delete();
      hist_rd.delete();
    end

    cg_instr.sample();
    if (is_branch(op)) begin
      taken = (t.pc_wdata != t.pc_rdata + 4);
      cg_branch.sample();
    end
    if (producer(op) == P_CSR) begin
      csr_addr = t.insn[31:20];
      cg_csr.sample();
    end
    sample_hazards(t);

    hist_op.push_front(op);
    hist_rd.push_front(producer(op) == P_NONE ? 5'd0 : t.insn[11:7]);
    if (hist_op.size() > 3) begin
      void'(hist_op.pop_back());
      void'(hist_rd.pop_back());
    end
  endfunction

  // For each source register, the nearest older instruction that wrote it.
  protected function void sample_hazards(rvfi_item t);
    bit [4:0]  rs[2] = '{t.insn[19:15], t.insn[24:20]};
    consumer_e how;
    for (int s = 0; s < 2; s++) begin
      if (!reads(op, s + 1, how) || rs[s] == 0) continue;
      foreach (hist_rd[d]) begin
        if (hist_rd[d] == rs[s]) begin
          cg_hazard.sample(producer(hist_op[d]), how, d + 1);
          break;
        end
      end
    end
  endfunction

  function void write_obi(obi_item t);
    obi_we  = t.we;
    obi_err = t.rsp_err;
    obi_gnt = t.gnt_delay;
    obi_rsp = t.rsp_delay;
    case (t.be)
      4'b0001: begin obi_size = S_BYTE; obi_offset = 0; end
      4'b0010: begin obi_size = S_BYTE; obi_offset = 1; end
      4'b0100: begin obi_size = S_BYTE; obi_offset = 2; end
      4'b1000: begin obi_size = S_BYTE; obi_offset = 3; end
      4'b0011: begin obi_size = S_HALF; obi_offset = 0; end
      4'b1100: begin obi_size = S_HALF; obi_offset = 2; end
      default: begin obi_size = S_WORD; obi_offset = 0; end
    endcase
    cg_obi.sample();
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COV", $sformatf({"instructions %0.1f%%, branches %0.1f%%, hazards %0.1f%%, ",
                                "CSRs %0.1f%%, traps %0.1f%%, interrupts %0.1f%%, data port %0.1f%% (COV=1)"},
                               cg_instr.get_coverage(), cg_branch.get_coverage(),
                               cg_hazard.get_coverage(), cg_csr.get_coverage(),
                               cg_trap.get_coverage(), cg_irq.get_coverage(),
                               cg_obi.get_coverage()), UVM_LOW)
  endfunction

endclass
