// The timer as a watchdog of a job that cannot end, and the recovery (SYS-04, TMR-02; test
// soc_watchdog of verif/uvm/top).
//
// The coprocessor is told M x N x K, but the DMA is programmed for the first tile row only: one
// panel of A, one pass of B. The array computes tile row 0 and waits for data that never comes;
// channel 2 waits for C. The timer, armed for WD_CYCLES, interrupts the wait. The program then
// checks the state it diagnoses (channels 0 and 1 DONE, channel 2 and the coprocessor BUSY, tile
// row 0 of C already in L2), recovers by sending the rest of A and B, checks the whole C, and runs
// a correct job after it to show nothing was left behind in the FIFOs.
//
// SOC_ARGS: m, n, k (default 16 x 16 x 16, at least two tile rows), seed. arg[0] the watchdog in
// cycles (default 20000). result[0] = mtime when the watchdog fired.
#include "matrix.h"
#include "timer.h"

#define WD_ERR_NO_FIRE   0x20u   // the job ended although it could not
#define WD_ERR_STATE     0x21u   // channel or coprocessor state other than the diagnosed stall
#define WD_ERR_RECOVERY  0x22u   // the watchdog fired again during the recovery
#define WD_ERR_ROW0      0x23u   // tile row 0 not in L2 when the watchdog fired

static volatile uint32_t wd_fired;
static volatile uint64_t wd_mtime;

static void TRAP_HANDLER handler(void) {
  uint32_t cause = CSR_READ(mcause);
  if (cause == MCAUSE_IRQ_TIMER) {
    timer_disarm();
    wd_mtime = timer_read_mtime();
    wd_fired = 1;
  } else if (cause == MCAUSE_IRQ_EXTERNAL) {
    mm_irq();
  } else {
    trap_fail(cause);
  }
}

static void wd_arm(uint32_t cycles) {
  wd_fired = 0;
  timer_write_mtimecmp(timer_read_mtime() + cycles);
}

int main(void) {
  uint32_t m = 16, n = 16, k = 16, seed = 1, wd = 20000;
  if (soc_args_valid()) {
    m    = SOC_ARGS->m;
    n    = SOC_ARGS->n;
    k    = SOC_ARGS->k;
    seed = SOC_ARGS->seed;
    if (SOC_ARGS->arg[0]) wd = SOC_ARGS->arg[0];
  }
  if (!mm_dims_ok(m, n, k) || m < 16u) return MM_ERR_ARGS;
  uint32_t ti = m / 8u, tj = n / 8u;

  mm_fill(m, n, k, seed);
  mm_fill_c(m, n, MM_C_FILL);
  trap_install(handler);
  irq_enable(MIE_MTIE);

  // The inconsistent job: DIM_M = m, but A and B for the first tile row only.
  mmio_write32(COP_DIM_M, m);
  mmio_write32(COP_DIM_N, n);
  mmio_write32(COP_DIM_K, k);
  mmio_write32(COP_CTRL, COP_CTRL_START);
  dma_config(DMA_CH_C, L2_C_BUF, 4u * m * n, 1u, 0u, 1u, 0u);
  dma_config(DMA_CH_A, L2_A_BUF, 8u * k, tj, 0u, 1u, 0u);
  dma_config(DMA_CH_B, L2_B_BUF, k * n, 1u, 0u, 1u, 0u);
  wd_arm(wd);
  dma_start(DMA_CH_C, 0);
  dma_start(DMA_CH_A, 0);
  dma_start(DMA_CH_B, 0);

  while (!wd_fired) {
    if (dma_status(DMA_CH_C) & (DMA_STATUS_DONE | DMA_STATUS_ERR)) return WD_ERR_NO_FIRE;
  }
  SOC_ARGS->result[0] = (uint32_t)wd_mtime;

  // The stall: A and B sent, C and the coprocessor waiting.
  if (dma_status(DMA_CH_A) != DMA_STATUS_DONE || dma_status(DMA_CH_B) != DMA_STATUS_DONE ||
      dma_status(DMA_CH_C) != DMA_STATUS_BUSY || mmio_read32(COP_STATUS) != COP_STATUS_BUSY) {
    return WD_ERR_STATE;
  }
  // Tile row 0 was computed and written.
  if (mm_check(8u, n, k, 8u * n, seed) != 0) return WD_ERR_ROW0;

  // Recovery: the panels of A of tile rows 1 to ti - 1, and B once for each.
  dma_clear(DMA_CH_A);
  dma_clear(DMA_CH_B);
  dma_config(DMA_CH_A, L2_A_BUF + 8u * k, 8u * k, tj, 0u, ti - 1u, 8u * k);
  dma_config(DMA_CH_B, L2_B_BUF, k * n, ti - 1u, 0u, 1u, 0u);
  wd_arm(wd * ti);
  dma_start(DMA_CH_A, 0);
  dma_start(DMA_CH_B, 0);
  for (uint32_t ch = 0; ch < 3u; ch++) mm_dma_status[ch] = 0;
  while (!(dma_status(DMA_CH_C) & (DMA_STATUS_DONE | DMA_STATUS_ERR))) {
    if (wd_fired) return WD_ERR_RECOVERY;
  }
  uint32_t err = mm_wait(0, 0);
  if (err) return err;
  timer_disarm();
  err = mm_check(m, n, k, 256u, seed);
  if (err) return err;

  // A correct job after it, by interrupt this time.
  irq_enable(MIE_MEIE);
  mm_fill_c(m, n, MM_C_FILL);
  mm_start(m, n, k, 1);
  err = mm_wait(1, 0);
  if (err) return err;
  irq_disable(MIE_MTIE | MIE_MEIE);
  return mm_check(m, n, k, 256u, seed);
}
