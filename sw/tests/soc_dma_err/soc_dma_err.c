// DMA AXI4 error handling and recovery on soc_top (SYS-09, DMA-05, DMA-06; test soc_dma_err_test):
//   1. Polled (IRQ_EN=0): Ch0 (A) unmapped read, Ch1 (B) past-L2 read, Ch2 (C) unmapped write
//      during an 8x8x8 tile -> STATUS.ERR set, MEIP stays low, W1C clears ERR.
//   2. Interrupt-driven (IRQ_EN=1): Ch0 error, Ch1 error, simultaneous Ch0+Ch1 errors (MEIP stays
//      high until BOTH are cleared), and Ch2 write error during an 8x8x8 tile -> MEIP taken.
//   3. Clean recovery: valid 16x16x16 matrix multiplication by interrupt, C verified bit-exact.
// Returns 0 or the failing CHECK index (check.h).
#include "check.h"
#include "matrix.h"

#define UNMAPPED_DMA_ADDR 0x30000000u
#define PAST_L2_DMA_ADDR  (L2_BASE + L2_SIZE)

static volatile uint32_t ext_irqs;
static volatile uint32_t irq_ch_err[3];
static volatile uint32_t irq_ch_done[3];

static void TRAP_HANDLER handler(void) {
  uint32_t cause = CSR_READ(mcause);
  if (cause != MCAUSE_IRQ_EXTERNAL) trap_fail(cause);
  ext_irqs++;
  for (uint32_t ch = 0; ch < 3u; ch++) {
    uint32_t st = dma_status(ch);
    if (st & DMA_STATUS_ERR)  irq_ch_err[ch]++;
    if (st & DMA_STATUS_DONE) irq_ch_done[ch]++;
    if (st & (DMA_STATUS_DONE | DMA_STATUS_ERR)) dma_clear(ch);
  }
  mm_end = 1;
}

static uint32_t wait_not_busy(uint32_t ch) {
  uint32_t st = 0;
  for (uint32_t i = 0; i < 100000u; i++) {
    st = dma_status(ch);
    if (!(st & DMA_STATUS_BUSY)) return st;
  }
  return 0xFFFFFFFFu;
}

static int meip_high(void) {
  return (CSR_READ(mip) & MIP_MEIP) != 0;
}

// Launch one 8x8x8 tile with Ch0/Ch1 reading valid L2 and Ch2 writing to an unmapped address.
// All 16 C beats (256 B) fit in Ch2's FIFO, so the coprocessor finishes cleanly while Ch2 errors.
static void run_ch2_err_tile(int irq_en) {
  mmio_write32(COP_DIM_M, 8u);
  mmio_write32(COP_DIM_N, 8u);
  mmio_write32(COP_DIM_K, 8u);
  mmio_write32(COP_CTRL, COP_CTRL_START);
  dma_config(DMA_CH_C, UNMAPPED_DMA_ADDR, 256u, 1u, 0u, 1u, 0u);
  dma_config(DMA_CH_A, L2_A_BUF, 64u, 1u, 0u, 1u, 0u);
  dma_config(DMA_CH_B, L2_B_BUF, 64u, 1u, 0u, 1u, 0u);
  dma_start(DMA_CH_C, irq_en);
  dma_start(DMA_CH_A, 0);
  dma_start(DMA_CH_B, 0);
}

int main(void) {
  trap_install(handler);
  mm_fill(16u, 16u, 16u, 0x12345678u);

  // ---- 1. Polled errors (IRQ_EN = 0): ERR set, MEIP remains 0 ----
  // Use multi-row (CNT1=2) transfers so dma_addr_gen is still active when Burst 1 gets DECERR,
  // exercising gen_abort on all three channels.
  dma_config(DMA_CH_A, UNMAPPED_DMA_ADDR, 64u, 2u, 64u, 1u, 0u);
  dma_start(DMA_CH_A, 0);
  CHECK(wait_not_busy(DMA_CH_A) == DMA_STATUS_ERR);
  CHECK(!meip_high());
  CHECK(dma_status(DMA_CH_B) == 0u && dma_status(DMA_CH_C) == 0u);
  dma_clear(DMA_CH_A);
  CHECK(dma_status(DMA_CH_A) == 0u);

  dma_config(DMA_CH_B, PAST_L2_DMA_ADDR, 64u, 2u, 64u, 1u, 0u);
  dma_start(DMA_CH_B, 0);
  CHECK(wait_not_busy(DMA_CH_B) == DMA_STATUS_ERR);
  CHECK(!meip_high());
  CHECK(dma_status(DMA_CH_A) == 0u && dma_status(DMA_CH_C) == 0u);
  dma_clear(DMA_CH_B);
  CHECK(dma_status(DMA_CH_B) == 0u);

  // Ch2 multi-burst error: 8x8x8 tile produces 256 B (16 beats). Configure Ch2 as 2x256 B rows to
  // UNMAPPED_DMA_ADDR so Ch2 buffers the entire tile (16 beats, leaving the C FIFO empty regardless
  // of clk_acc_i), then Burst 1 gets DECERR and aborts Row 2 in dma_addr_gen.
  mmio_write32(COP_DIM_M, 8u);
  mmio_write32(COP_DIM_N, 8u);
  mmio_write32(COP_DIM_K, 8u);
  mmio_write32(COP_CTRL, COP_CTRL_START);
  dma_config(DMA_CH_C, UNMAPPED_DMA_ADDR, 256u, 2u, 256u, 1u, 0u);
  dma_config(DMA_CH_A, L2_A_BUF, 64u, 1u, 0u, 1u, 0u);
  dma_config(DMA_CH_B, L2_B_BUF, 64u, 1u, 0u, 1u, 0u);
  dma_start(DMA_CH_C, 0);
  dma_start(DMA_CH_A, 0);
  dma_start(DMA_CH_B, 0);
  CHECK(wait_not_busy(DMA_CH_C) == DMA_STATUS_ERR);
  CHECK(wait_not_busy(DMA_CH_A) == DMA_STATUS_DONE);
  CHECK(wait_not_busy(DMA_CH_B) == DMA_STATUS_DONE);
  CHECK(!meip_high());
  for (uint32_t i = 0; i < 10000u && !(mmio_read32(COP_STATUS) & COP_STATUS_DONE); i++) {
  }
  CHECK(mmio_read32(COP_STATUS) == COP_STATUS_DONE);
  mmio_write32(COP_STATUS, COP_STATUS_DONE);
  dma_clear(DMA_CH_A);
  dma_clear(DMA_CH_B);
  dma_clear(DMA_CH_C);

  // ---- 2. Interrupt-driven errors (IRQ_EN = 1) ----
  irq_enable(MIE_MEIE);

  // Ch0 error -> external interrupt
  ext_irqs = 0;
  irq_ch_err[0] = irq_ch_err[1] = irq_ch_err[2] = 0;
  dma_config(DMA_CH_A, UNMAPPED_DMA_ADDR, 64u, 1u, 0u, 1u, 0u);
  dma_start(DMA_CH_A, 1);
  for (uint32_t i = 0; i < 100000u && ext_irqs == 0u; i++) {
  }
  CHECK(ext_irqs == 1u && irq_ch_err[0] == 1u && irq_ch_err[1] == 0u && irq_ch_err[2] == 0u);
  CHECK(!meip_high());

  // Ch1 error -> external interrupt
  dma_config(DMA_CH_B, PAST_L2_DMA_ADDR, 64u, 1u, 0u, 1u, 0u);
  dma_start(DMA_CH_B, 1);
  for (uint32_t i = 0; i < 100000u && ext_irqs < 2u; i++) {
  }
  CHECK(ext_irqs == 2u && irq_ch_err[1] == 1u);
  CHECK(!meip_high());

  // Simultaneous Ch0 + Ch1 errors with MIE masked: MEIP stays high until BOTH are cleared.
  CSR_CLEAR(mstatus, MSTATUS_MIE);
  dma_config(DMA_CH_A, UNMAPPED_DMA_ADDR, 64u, 1u, 0u, 1u, 0u);
  dma_config(DMA_CH_B, PAST_L2_DMA_ADDR, 64u, 1u, 0u, 1u, 0u);
  dma_start(DMA_CH_A, 1);
  dma_start(DMA_CH_B, 1);
  CHECK(wait_not_busy(DMA_CH_A) == DMA_STATUS_ERR);
  CHECK(wait_not_busy(DMA_CH_B) == DMA_STATUS_ERR);
  CHECK(meip_high());
  dma_clear(DMA_CH_A);
  (void)dma_status(DMA_CH_A);
  CHECK(meip_high());   // Ch1 ERR still holds irq_o high
  dma_clear(DMA_CH_B);
  (void)dma_status(DMA_CH_B);
  CHECK(!meip_high());
  CSR_SET(mstatus, MSTATUS_MIE);

  // Ch2 write error -> external interrupt
  run_ch2_err_tile(1);
  for (uint32_t i = 0; i < 100000u && ext_irqs < 3u; i++) {
  }
  CHECK(ext_irqs == 3u && irq_ch_err[2] == 1u);
  CHECK(wait_not_busy(DMA_CH_A) != 0xFFFFFFFFu);
  CHECK(wait_not_busy(DMA_CH_B) != 0xFFFFFFFFu);
  for (uint32_t i = 0; i < 10000u && !(mmio_read32(COP_STATUS) & COP_STATUS_DONE); i++) {
  }
  CHECK(mmio_read32(COP_STATUS) == COP_STATUS_DONE);
  mmio_write32(COP_STATUS, COP_STATUS_DONE);
  dma_clear(DMA_CH_A);
  dma_clear(DMA_CH_B);
  dma_clear(DMA_CH_C);

  // ---- 3. Clean recovery: 16x16x16 matmul via interrupt ----
  mm_fill_c(16u, 16u, MM_C_FILL);
  mm_end = 0;
  cop_matmul_start(16u, 16u, 16u, 1);
  for (uint32_t i = 0; i < 200000u && !mm_end; i++) {
  }
  CHECK(mm_end == 1u && ext_irqs == 4u);
  CHECK(mmio_read32(COP_STATUS) == COP_STATUS_DONE);
  mmio_write32(COP_STATUS, COP_STATUS_DONE);
  irq_disable(MIE_MEIE);
  CHECK(mm_check(16u, 16u, 16u, 256u, 0x12345678u) == 0u);

  SOC_ARGS->result[0] = ext_irqs;
  return 0;
}
