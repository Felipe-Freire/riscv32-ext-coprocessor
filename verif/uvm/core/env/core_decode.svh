// RV32I + Zicsr decoding for the coverage: the mnemonic of an instruction word and the registers
// it reads and writes. Independent of the RTL decoder on purpose.

typedef enum {
  I_LUI, I_AUIPC, I_JAL, I_JALR,
  I_BEQ, I_BNE, I_BLT, I_BGE, I_BLTU, I_BGEU,
  I_LB, I_LH, I_LW, I_LBU, I_LHU,
  I_SB, I_SH, I_SW,
  I_ADDI, I_SLTI, I_SLTIU, I_XORI, I_ORI, I_ANDI, I_SLLI, I_SRLI, I_SRAI,
  I_ADD, I_SUB, I_SLL, I_SLT, I_SLTU, I_XOR, I_SRL, I_SRA, I_OR, I_AND,
  I_FENCE, I_ECALL, I_EBREAK, I_MRET, I_WFI,
  I_CSRRW, I_CSRRS, I_CSRRC, I_CSRRWI, I_CSRRSI, I_CSRRCI,
  I_ILLEGAL
} instr_e;

// What the instruction is, for the hazard coverage: who produces rd, who consumes rs1 / rs2.
typedef enum { P_ALU, P_LOAD, P_CSR, P_LINK, P_NONE } producer_e;
typedef enum { C_ALU, C_BRANCH, C_JALR, C_LOAD_ADDR, C_STORE_ADDR, C_STORE_DATA, C_CSR } consumer_e;

function automatic instr_e decode(bit [31:0] insn);
  bit [6:0] opcode = insn[6:0];
  bit [2:0] f3     = insn[14:12];
  bit [6:0] f7     = insn[31:25];
  case (opcode)
    7'b0110111: return I_LUI;
    7'b0010111: return I_AUIPC;
    7'b1101111: return I_JAL;
    7'b1100111: return f3 == 3'b000 ? I_JALR : I_ILLEGAL;
    7'b1100011: case (f3)
                  3'b000: return I_BEQ;  3'b001: return I_BNE;
                  3'b100: return I_BLT;  3'b101: return I_BGE;
                  3'b110: return I_BLTU; 3'b111: return I_BGEU;
                  default: return I_ILLEGAL;
                endcase
    7'b0000011: case (f3)
                  3'b000: return I_LB;  3'b001: return I_LH; 3'b010: return I_LW;
                  3'b100: return I_LBU; 3'b101: return I_LHU;
                  default: return I_ILLEGAL;
                endcase
    7'b0100011: case (f3)
                  3'b000: return I_SB; 3'b001: return I_SH; 3'b010: return I_SW;
                  default: return I_ILLEGAL;
                endcase
    7'b0010011: case (f3)
                  3'b000: return I_ADDI;  3'b010: return I_SLTI; 3'b011: return I_SLTIU;
                  3'b100: return I_XORI;  3'b110: return I_ORI;  3'b111: return I_ANDI;
                  3'b001: return f7 == 7'b0000000 ? I_SLLI : I_ILLEGAL;
                  3'b101: return f7 == 7'b0000000 ? I_SRLI :
                                 f7 == 7'b0100000 ? I_SRAI : I_ILLEGAL;
                endcase
    7'b0110011: case ({f7, f3})
                  10'b0000000_000: return I_ADD;  10'b0100000_000: return I_SUB;
                  10'b0000000_001: return I_SLL;  10'b0000000_010: return I_SLT;
                  10'b0000000_011: return I_SLTU; 10'b0000000_100: return I_XOR;
                  10'b0000000_101: return I_SRL;  10'b0100000_101: return I_SRA;
                  10'b0000000_110: return I_OR;   10'b0000000_111: return I_AND;
                  default: return I_ILLEGAL;
                endcase
    7'b0001111: return f3 == 3'b000 ? I_FENCE : I_ILLEGAL;   // FENCE.I is not implemented
    7'b1110011: case (f3)
                  3'b000: case (insn)
                            32'h0000_0073: return I_ECALL;
                            32'h0010_0073: return I_EBREAK;
                            32'h3020_0073: return I_MRET;
                            32'h1050_0073: return I_WFI;
                            default:       return I_ILLEGAL;
                          endcase
                  3'b001: return I_CSRRW;  3'b010: return I_CSRRS;  3'b011: return I_CSRRC;
                  3'b101: return I_CSRRWI; 3'b110: return I_CSRRSI; 3'b111: return I_CSRRCI;
                  default: return I_ILLEGAL;
                endcase
    default: return I_ILLEGAL;
  endcase
endfunction

function automatic producer_e producer(instr_e op);
  case (op)
    I_LB, I_LH, I_LW, I_LBU, I_LHU:                         return P_LOAD;
    I_CSRRW, I_CSRRS, I_CSRRC, I_CSRRWI, I_CSRRSI, I_CSRRCI: return P_CSR;
    I_JAL, I_JALR:                                          return P_LINK;
    I_BEQ, I_BNE, I_BLT, I_BGE, I_BLTU, I_BGEU, I_SB, I_SH, I_SW,
    I_FENCE, I_ECALL, I_EBREAK, I_MRET, I_WFI, I_ILLEGAL:   return P_NONE;
    default:                                                return P_ALU;
  endcase
endfunction

function automatic bit is_branch(instr_e op);
  return op inside {I_BEQ, I_BNE, I_BLT, I_BGE, I_BLTU, I_BGEU};
endfunction

function automatic bit is_store(instr_e op);
  return op inside {I_SB, I_SH, I_SW};
endfunction

function automatic bit is_load(instr_e op);
  return op inside {I_LB, I_LH, I_LW, I_LBU, I_LHU};
endfunction

// How the instruction reads rs1 (src = 1) or rs2 (src = 2); 0 when it does not read it.
function automatic bit reads(instr_e op, int src, output consumer_e how);
  if (op inside {I_ADD, I_SUB, I_SLL, I_SLT, I_SLTU, I_XOR, I_SRL, I_SRA, I_OR, I_AND}) begin
    how = C_ALU;
    return 1'b1;
  end
  if (is_branch(op)) begin
    how = C_BRANCH;
    return 1'b1;
  end
  if (is_store(op)) begin
    how = (src == 1) ? C_STORE_ADDR : C_STORE_DATA;
    return 1'b1;
  end
  if (src == 2) return 1'b0;
  if (op inside {I_ADDI, I_SLTI, I_SLTIU, I_XORI, I_ORI, I_ANDI, I_SLLI, I_SRLI, I_SRAI}) begin
    how = C_ALU;
    return 1'b1;
  end
  if (is_load(op)) begin
    how = C_LOAD_ADDR;
    return 1'b1;
  end
  if (op == I_JALR) begin
    how = C_JALR;
    return 1'b1;
  end
  if (op inside {I_CSRRW, I_CSRRS, I_CSRRC}) begin
    how = C_CSR;
    return 1'b1;
  end
  return 1'b0;
endfunction
