// Interrupt priority, masking, in-flight memory blocking (CORE-21), and MRET re-entry (CORE-22)
// on soc_top (SYS-11; test soc_irq_stress_test).
// Exercises every corner of cg_irq:
//   1. Timer unmasked during pure ALU loop (blocked=0, latency=now, masked=0).
//   2. External (DMA) unmasked during pure ALU loop (blocked=0, latency=now, masked=0).
//   3. Timer arriving during dense L2 accesses & Core x DMA contention (blocked=1, short_/long_).
//   4. External arriving during dense L2 Bank 1 accesses (blocked=1, short_/long_).
//   5. Timer raised while masked (MIE=0), then unmasked (masked=1, kind=timer).
//   6. External raised while masked (MIE=0), then unmasked (masked=1, kind=external).
//   7. Both MTIP and MEIP pending & enabled simultaneously: external taken first (MEI > MTI),
//      then MRET immediately re-enters handler for timer (both=1, mret_reenter=1).
// Returns 0 or the failing CHECK index (check.h).
#include "check.h"
#include "matrix.h"
#include "timer.h"

#define LOG_MAX 16u

static volatile uint32_t irq_log[LOG_MAX];
static volatile uint32_t irq_cnt;
static volatile uint32_t tmr_irqs, ext_irqs;

static void TRAP_HANDLER handler(void) {
  uint32_t cause = CSR_READ(mcause);
  if (irq_cnt < LOG_MAX) irq_log[irq_cnt] = cause;
  irq_cnt++;
  if (cause == MCAUSE_IRQ_EXTERNAL) {
    ext_irqs++;
    for (uint32_t ch = 0; ch < 3u; ch++) {
      uint32_t st = dma_status(ch);
      if (st & (DMA_STATUS_DONE | DMA_STATUS_ERR)) dma_clear(ch);
    }
    mm_end = 1;
  } else if (cause == MCAUSE_IRQ_TIMER) {
    tmr_irqs++;
    timer_disarm();
  } else {
    trap_fail(cause);
  }
}

// Pure ALU delay loop (no loads/stores) so an interrupt can be taken immediately (blocked=0).
static void alu_spin(uint32_t iters) {
  __asm__ volatile(
    "1:\n"
    "  addi %0, %0, -1\n"
    "  bnez %0, 1b\n"
    : "+r"(iters)
  );
}

// Dense L2 access burst (keeps MEM busy with multi-cycle accesses so irq_allowed drops to 0).
static void l2_dense_burst(uint32_t base, uint32_t rounds) {
  register uint32_t p = base;
  register uint32_t n = rounds;
  __asm__ volatile(
    "1:\n"
    "  sw   zero, 0(%[p])\n"
    "  lw   t0,   0(%[p])\n"
    "  sw   t0,   4(%[p])\n"
    "  lw   t1,   4(%[p])\n"
    "  sw   t1,   8(%[p])\n"
    "  lw   t2,   8(%[p])\n"
    "  sw   t2,  12(%[p])\n"
    "  lw   t3,  12(%[p])\n"
    "  addi %[n], %[n], -1\n"
    "  bnez %[n], 1b\n"
    : [n] "+r"(n)
    : [p] "r"(p)
    : "t0", "t1", "t2", "t3", "memory"
  );
}

int main(void) {
  trap_install(handler);
  mm_fill(16u, 16u, 16u, 0x31415926u);

  // ---- 1. Timer during pure ALU spin (blocked=0, latency=now, masked=0) ----
  tmr_irqs = 0;
  irq_enable(MIE_MTIE);
  timer_write_mtimecmp(timer_read_mtime() + 60u);
  alu_spin(120u);
  for (uint32_t i = 0; i < 10000u && tmr_irqs == 0u; i++) {
  }
  CHECK(tmr_irqs == 1u);
  irq_disable(MIE_MTIE);

  // ---- 2. External (DMA) during pure ALU spin (blocked=0, latency=now, masked=0) ----
  ext_irqs = 0;
  mm_fill_c(8u, 8u, MM_C_FILL);
  irq_enable(MIE_MEIE);
  mm_start(8u, 8u, 8u, 1);
  alu_spin(400u);
  for (uint32_t i = 0; i < 50000u && ext_irqs == 0u; i++) {
  }
  CHECK(ext_irqs == 1u);
  for (uint32_t i = 0; i < 10000u && (mmio_read32(COP_STATUS) & COP_STATUS_BUSY); i++) {
  }
  CHECK(mmio_read32(COP_STATUS) == COP_STATUS_DONE);
  mmio_write32(COP_STATUS, COP_STATUS_DONE);
  irq_disable(MIE_MEIE);

  // ---- 3. Timer during dense L2 accesses + DMA contention (blocked=1, short_/long_) ----
  tmr_irqs = 0;
  mm_fill_c(16u, 16u, MM_C_FILL);
  irq_enable(MIE_MTIE);
  // Launch a polled 16x16x16 matmul to create DMA traffic on Bank 0 while core hammers Bank 0.
  mm_start(16u, 16u, 16u, 0);
  timer_write_mtimecmp(timer_read_mtime() + 45u);
  l2_dense_burst(L2_B_BUF + 0x2000u, 40u);
  CHECK(tmr_irqs == 1u);
  // Repeat once more without DMA contention to sample short_ as well.
  CHECK(mm_wait(0, 0) == 0u);
  timer_write_mtimecmp(timer_read_mtime() + 30u);
  l2_dense_burst(L2_B_BUF + 0x2000u, 30u);
  CHECK(tmr_irqs == 2u);
  irq_disable(MIE_MTIE);

  // ---- 4. External (DMA) during dense L2 Bank 1 accesses (blocked=1, short_/long_) ----
  ext_irqs = 0;
  mm_fill_c(16u, 16u, MM_C_FILL);
  irq_enable(MIE_MEIE);
  mm_start(16u, 16u, 16u, 1);
  for (uint32_t tries = 0; tries < 200u && ext_irqs == 0u; tries++) {
    l2_dense_burst(L2_C_BUF + 0x4000u, 4u);
  }
  CHECK(ext_irqs == 1u);
  for (uint32_t i = 0; i < 10000u && (mmio_read32(COP_STATUS) & COP_STATUS_BUSY); i++) {
  }
  CHECK(mmio_read32(COP_STATUS) == COP_STATUS_DONE);
  mmio_write32(COP_STATUS, COP_STATUS_DONE);
  irq_disable(MIE_MEIE);

  // ---- 5. Timer raised while masked (MIE=0), then unmasked ----
  tmr_irqs = 0;
  CSR_CLEAR(mstatus, MSTATUS_MIE);
  CSR_SET(mie, MIE_MTIE);
  timer_write_mtimecmp(timer_read_mtime() + 20u);
  while (!(CSR_READ(mip) & MIP_MTIP)) {
  }
  CHECK(tmr_irqs == 0u);
  CSR_SET(mstatus, MSTATUS_MIE);
  alu_spin(10u);
  CHECK(tmr_irqs == 1u);
  irq_disable(MIE_MTIE);

  // ---- 6. External raised while masked (MIE=0), then unmasked ----
  ext_irqs = 0;
  CSR_CLEAR(mstatus, MSTATUS_MIE);
  CSR_SET(mie, MIE_MEIE);
  // Unmapped DMA read with IRQ_EN=1 immediately receives DECERR and asserts MEIP.
  dma_config(DMA_CH_A, 0x30000000u, 64u, 1u, 0u, 1u, 0u);
  dma_start(DMA_CH_A, 1);
  while (!(CSR_READ(mip) & MIP_MEIP)) {
  }
  CHECK(ext_irqs == 0u);
  CSR_SET(mstatus, MSTATUS_MIE);
  alu_spin(10u);
  CHECK(ext_irqs == 1u);
  irq_disable(MIE_MEIE);

  // ---- 7. Simultaneous MEIP + MTIP: MEI has priority over MTI, MRET re-enters for MTI ----
  irq_cnt  = 0;
  tmr_irqs = 0;
  ext_irqs = 0;
  CSR_CLEAR(mstatus, MSTATUS_MIE);
  CSR_SET(mie, MIE_MTIE | MIE_MEIE);

  dma_config(DMA_CH_A, 0x30000000u, 64u, 1u, 0u, 1u, 0u);
  dma_start(DMA_CH_A, 1);
  timer_write_mtimecmp(timer_read_mtime() + 20u);
  while ((CSR_READ(mip) & (MIP_MEIP | MIP_MTIP)) != (MIP_MEIP | MIP_MTIP)) {
  }
  CHECK(irq_cnt == 0u);
  // Enabling MIE now must take MEIP first, then upon MRET immediately take MTIP.
  CSR_SET(mstatus, MSTATUS_MIE);
  alu_spin(16u);
  CHECK(irq_cnt == 2u);
  CHECK(irq_log[0] == MCAUSE_IRQ_EXTERNAL);
  CHECK(irq_log[1] == MCAUSE_IRQ_TIMER);
  CHECK(ext_irqs == 1u && tmr_irqs == 1u);

  irq_disable(MIE_MTIE | MIE_MEIE);
  SOC_ARGS->result[0] = irq_cnt;
  return 0;
}
