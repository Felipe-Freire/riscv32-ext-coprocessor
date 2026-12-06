// Backdoor of the memories of soc_top, for the test (program images, parameters, matrices, results)
// and the scoreboards (the final contents). Word indices from each memory's base; an L2 row is
// 16 bytes of one bank.
//
// RTL: the bd_write / bd_read of mem_tcm and mem_l2_bank, which reach the RAM of either MEM_TECH.
// Gate level: the mem array of each OpenRAM macro model (sram_sp_2048x32_m8), by its instance
// name in the netlist, which keeps the hierarchy (syn/genus/syn.tcl, auto_ungroup none). A TCM is
// four macros stacked in depth (word i in macro i / 2048), an L2 bank four side by side in width
// (bits 32c+31:32c of row r in macro c). Escaped names cannot be built from a variable, hence the
// cases.
interface top_bd_if;

`ifndef GLS

  function automatic void itcm_write(int unsigned i, logic [31:0] d);
    tb_top.dut.u_itcm.bd_write(i, d);
  endfunction

  function automatic logic [31:0] itcm_read(int unsigned i);
    return tb_top.dut.u_itcm.bd_read(i);
  endfunction

  function automatic void dtcm_write(int unsigned i, logic [31:0] d);
    tb_top.dut.u_dtcm.bd_write(i, d);
  endfunction

  function automatic logic [31:0] dtcm_read(int unsigned i);
    return tb_top.dut.u_dtcm.bd_read(i);
  endfunction

  function automatic void l2_write(int unsigned bank, int unsigned row, logic [127:0] d);
    if (bank == 0) tb_top.dut.gen_l2[0].u_bank.bd_write(row, d);
    else           tb_top.dut.gen_l2[1].u_bank.bd_write(row, d);
  endfunction

  function automatic logic [127:0] l2_read(int unsigned bank, int unsigned row);
    if (bank == 0) return tb_top.dut.gen_l2[0].u_bank.bd_read(row);
    else           return tb_top.dut.gen_l2[1].u_bank.bd_read(row);
  endfunction

`else

  function automatic void itcm_write(int unsigned i, logic [31:0] d);
    case (i / 2048)
      0: tb_top.dut.u_itcm.u_ram.\gen_row[0].gen_col[0].u_macro .mem[i % 2048] = d;
      1: tb_top.dut.u_itcm.u_ram.\gen_row[1].gen_col[0].u_macro .mem[i % 2048] = d;
      2: tb_top.dut.u_itcm.u_ram.\gen_row[2].gen_col[0].u_macro .mem[i % 2048] = d;
      3: tb_top.dut.u_itcm.u_ram.\gen_row[3].gen_col[0].u_macro .mem[i % 2048] = d;
    endcase
  endfunction

  function automatic logic [31:0] itcm_read(int unsigned i);
    case (i / 2048)
      0: return tb_top.dut.u_itcm.u_ram.\gen_row[0].gen_col[0].u_macro .mem[i % 2048];
      1: return tb_top.dut.u_itcm.u_ram.\gen_row[1].gen_col[0].u_macro .mem[i % 2048];
      2: return tb_top.dut.u_itcm.u_ram.\gen_row[2].gen_col[0].u_macro .mem[i % 2048];
      default: return tb_top.dut.u_itcm.u_ram.\gen_row[3].gen_col[0].u_macro .mem[i % 2048];
    endcase
  endfunction

  function automatic void dtcm_write(int unsigned i, logic [31:0] d);
    case (i / 2048)
      0: tb_top.dut.u_dtcm.u_ram.\gen_row[0].gen_col[0].u_macro .mem[i % 2048] = d;
      1: tb_top.dut.u_dtcm.u_ram.\gen_row[1].gen_col[0].u_macro .mem[i % 2048] = d;
      2: tb_top.dut.u_dtcm.u_ram.\gen_row[2].gen_col[0].u_macro .mem[i % 2048] = d;
      3: tb_top.dut.u_dtcm.u_ram.\gen_row[3].gen_col[0].u_macro .mem[i % 2048] = d;
    endcase
  endfunction

  function automatic logic [31:0] dtcm_read(int unsigned i);
    case (i / 2048)
      0: return tb_top.dut.u_dtcm.u_ram.\gen_row[0].gen_col[0].u_macro .mem[i % 2048];
      1: return tb_top.dut.u_dtcm.u_ram.\gen_row[1].gen_col[0].u_macro .mem[i % 2048];
      2: return tb_top.dut.u_dtcm.u_ram.\gen_row[2].gen_col[0].u_macro .mem[i % 2048];
      default: return tb_top.dut.u_dtcm.u_ram.\gen_row[3].gen_col[0].u_macro .mem[i % 2048];
    endcase
  endfunction

  function automatic void l2_write(int unsigned bank, int unsigned row, logic [127:0] d);
    if (bank == 0) begin
      tb_top.dut.\gen_l2[0].u_bank .u_ram.\gen_row[0].gen_col[0].u_macro .mem[row] = d[31:0];
      tb_top.dut.\gen_l2[0].u_bank .u_ram.\gen_row[0].gen_col[1].u_macro .mem[row] = d[63:32];
      tb_top.dut.\gen_l2[0].u_bank .u_ram.\gen_row[0].gen_col[2].u_macro .mem[row] = d[95:64];
      tb_top.dut.\gen_l2[0].u_bank .u_ram.\gen_row[0].gen_col[3].u_macro .mem[row] = d[127:96];
    end else begin
      tb_top.dut.\gen_l2[1].u_bank .u_ram.\gen_row[0].gen_col[0].u_macro .mem[row] = d[31:0];
      tb_top.dut.\gen_l2[1].u_bank .u_ram.\gen_row[0].gen_col[1].u_macro .mem[row] = d[63:32];
      tb_top.dut.\gen_l2[1].u_bank .u_ram.\gen_row[0].gen_col[2].u_macro .mem[row] = d[95:64];
      tb_top.dut.\gen_l2[1].u_bank .u_ram.\gen_row[0].gen_col[3].u_macro .mem[row] = d[127:96];
    end
  endfunction

  function automatic logic [127:0] l2_read(int unsigned bank, int unsigned row);
    if (bank == 0) begin
      return {tb_top.dut.\gen_l2[0].u_bank .u_ram.\gen_row[0].gen_col[3].u_macro .mem[row],
              tb_top.dut.\gen_l2[0].u_bank .u_ram.\gen_row[0].gen_col[2].u_macro .mem[row],
              tb_top.dut.\gen_l2[0].u_bank .u_ram.\gen_row[0].gen_col[1].u_macro .mem[row],
              tb_top.dut.\gen_l2[0].u_bank .u_ram.\gen_row[0].gen_col[0].u_macro .mem[row]};
    end else begin
      return {tb_top.dut.\gen_l2[1].u_bank .u_ram.\gen_row[0].gen_col[3].u_macro .mem[row],
              tb_top.dut.\gen_l2[1].u_bank .u_ram.\gen_row[0].gen_col[2].u_macro .mem[row],
              tb_top.dut.\gen_l2[1].u_bank .u_ram.\gen_row[0].gen_col[1].u_macro .mem[row],
              tb_top.dut.\gen_l2[1].u_bank .u_ram.\gen_row[0].gen_col[0].u_macro .mem[row]};
    end
  endfunction

`endif

endinterface
