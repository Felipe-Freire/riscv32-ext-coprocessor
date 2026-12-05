// Instruction port of rv32_core: a fetch every cycle the request is high, the word (or an access
// fault) one cycle later, held while the request is low (rtl/core/README.md, Ports).

interface ibus_if (
  input logic clk_i,
  input logic rst_ni
);

  logic        req;
  logic [31:0] addr;
  logic [31:0] rdata;
  logic        err;

endinterface
