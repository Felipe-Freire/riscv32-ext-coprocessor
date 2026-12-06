// Boot ROM: the code of sw/boot/boot.S at the reset vector, BOOT_ROM_SIZE bytes from
// BOOT_ROM_BASE, on the fetch port of the core (behind bus_fetch_demux). Logic, not a macro: the
// words come from mem_bootrom_rom.svh, which `make bootrom` generates and which is committed, and
// every word past them reads as 0, an illegal instruction.
//
// The fetch port takes the instruction one cycle after the request and expects it held while the
// request is low (rtl/core/README.md#ports): rdata_o is a register loaded only on req_i, 0 after
// reset. The word index is addr_i[$clog2(BOOT_ROM_SIZE)-1:2]; the demux checks the rest.
module mem_bootrom
  import soc_pkg::*;
(
  input  logic        clk_i,
  input  logic        rst_ni,

  input  logic        req_i,
  input  logic [31:0] addr_i,
  output logic [31:0] rdata_o
);

`include "mem_bootrom_rom.svh"

  localparam int unsigned IdxW = $clog2(BOOT_ROM_SIZE / 4);

  logic [IdxW-1:0] index;
  logic [31:0]     word, rdata_q;

  assign index = addr_i[2 +: IdxW];
  assign word  = (index < BootRomWords) ? BootRomData[index] : 32'h0;

  always_ff @(posedge clk_i or negedge rst_ni) begin : rdata_reg
    if (!rst_ni) begin
      rdata_q <= '0;
    end else if (req_i) begin
      rdata_q <= word;
    end
  end

  assign rdata_o = rdata_q;

`ifndef SYNTHESIS
  if (BootRomWords * 4 > BOOT_ROM_SIZE) begin : gen_too_big
    $fatal(1, "mem_bootrom: %0d words do not fit %0d bytes", BootRomWords, BOOT_ROM_SIZE);
  end
`endif

endmodule
