// Interrupt lines of rv32_core: level-sensitive, active high.

interface irq_if (
  input logic clk_i,
  input logic rst_ni
);

  logic irq_timer;      // MTIP
  logic irq_external;   // MEIP

endinterface
