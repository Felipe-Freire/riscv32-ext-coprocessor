// Interrupts of soc_top at the core: the lines from the timer and the DMA, the enables the core
// holds (mstatus.MIE, mie.MTIE, mie.MEIE), and when it takes one (rv32_csr irq_take). The
// testbench assigns them from inside the core, so this interface exists only at RTL.
//
// Checked here (CORE-20, DMA-06, TMR-02 at system level):
//   - an interrupt is taken only for a line that was high (the core registers the lines once);
//   - a line that stays high and enabled is taken within MaxLatency cycles: the core may only
//     delay it behind a load or store in flight (rv32_csr irq_allowed_i).
interface top_irq_if #(
  parameter int unsigned MaxLatency = 64
) (
  input logic clk_i,
  input logic rst_ni
);

  logic irq_timer;      // periph_timer irq_o
  logic irq_external;   // dma_top irq_o
  logic mie;            // mstatus.MIE
  logic mtie, meie;
  logic irq_take;       // the core takes an interrupt this cycle
  logic take_external;  // ... the external one (else the timer)
  logic blocked;        // a data access in MEM holds it back (irq_allowed_i low)
  logic mret_take;      // the core executes MRET this cycle

  clocking cb @(posedge clk_i);
    default input #1step;
    input rst_ni, irq_timer, irq_external, mie, mtie, meie, irq_take, take_external, blocked,
          mret_take;
  endclocking

  logic        pending;
  int unsigned wait_q;

  assign pending = mie && ((mtie && irq_timer) || (meie && irq_external));

  always_ff @(posedge clk_i or negedge rst_ni) begin : latency_cnt
    if (!rst_ni) begin
      wait_q <= 0;
    end else begin
      wait_q <= (pending && !irq_take) ? wait_q + 1 : 0;
    end
  end

  taken_for_a_line: assert property (@(posedge clk_i) disable iff (!rst_ni)
    irq_take |-> (take_external ? $past(irq_external) : $past(irq_timer)))
    else $error("%m: %s interrupt taken with its line low", take_external ? "external" : "timer");

  ext_has_priority: assert property (@(posedge clk_i) disable iff (!rst_ni)
    irq_take && $past(irq_external) && meie && $past(irq_timer) && mtie |-> take_external)
    else $error("%m: timer interrupt taken when external interrupt was also pending and enabled");

  known_irq: assert property (@(posedge clk_i) disable iff (!rst_ni)
    !$isunknown({irq_timer, irq_external, irq_take}))
    else $error("%m: unknown interrupt signal after reset");

  latency: assert property (@(posedge clk_i) disable iff (!rst_ni) wait_q != MaxLatency)
    else $error("%m: an enabled interrupt has been pending for %0d cycles", wait_q);

endinterface
