// Full bus routing, byte/halfword/word access, L2 128-bit lane, SLVERR across ALL peripherals,
// and direct back-to-back target transition stress on soc_top (SYS-13, BUS-01..03, COP-01;
// test soc_bus_stress_test).
// Closes cg_bus (x_size, x_resp, x_target_kind, cp_change) and cg_obi (cp_be, cg_obi_l2_lanes).
// Returns 0 or the failing CHECK index (check.h).
#include "check.h"
#include "coproc.h"
#include "dma.h"
#include "gpio.h"
#include "timer.h"
#include "trap.h"

static volatile uint32_t faults, last_cause;
static volatile uint32_t dtcm_scratch[4];

static void TRAP_HANDLER handler(void) {
  uint32_t cause = CSR_READ(mcause);
  if (cause & 0x80000000u) trap_fail(cause);
  last_cause = cause;
  faults++;
  CSR_WRITE(mepc, CSR_READ(mepc) + 4u);
}

// Exercise 1-, 2-, and 4-byte writes and reads on a 32-bit RW word (keeping bit 31 clear if mask).
static int check_rw_sizes(uint32_t addr, uint32_t hi_mask) {
  uint32_t w0 = 0x11223344u & hi_mask;
  mmio_write32(addr, w0);
  if (mmio_read32(addr) != w0) return 1;

  *(volatile uint8_t *)(addr + 0u) = 0xAAu;
  *(volatile uint8_t *)(addr + 1u) = 0xBBu;
  *(volatile uint8_t *)(addr + 2u) = 0xCCu;
  uint8_t b3 = (uint8_t)(0x55u & (hi_mask >> 24));
  *(volatile uint8_t *)(addr + 3u) = b3;

  uint32_t exp = ((uint32_t)b3 << 24) | 0x00CCBBAAu;
  if (mmio_read32(addr) != exp) return 2;
  if (*(volatile uint8_t *)(addr + 0u) != 0xAAu) return 3;
  if (*(volatile uint8_t *)(addr + 1u) != 0xBBu) return 4;
  if (*(volatile uint8_t *)(addr + 2u) != 0xCCu) return 5;
  if (*(volatile uint8_t *)(addr + 3u) != b3)    return 6;

  uint16_t hi16 = (uint16_t)(0x7654u & (hi_mask >> 16));
  *(volatile uint16_t *)(addr + 0u) = 0x3210u;
  *(volatile uint16_t *)(addr + 2u) = hi16;
  uint32_t exp2 = ((uint32_t)hi16 << 16) | 0x3210u;
  if (mmio_read32(addr) != exp2) return 7;
  if (*(volatile uint16_t *)(addr + 0u) != 0x3210u) return 8;
  if (*(volatile uint16_t *)(addr + 2u) != hi16)    return 9;
  return 0;
}

int main(void) {
  trap_install(handler);

  // ---- 1. Byte, halfword and word R/W on D-TCM ----
  CHECK(check_rw_sizes((uint32_t)&dtcm_scratch[0], 0xFFFFFFFFu) == 0);

  // ---- 2. Byte, halfword and word R/W across ALL 4 lanes of BOTH L2 banks ----
  for (uint32_t bank = 0; bank < 2u; bank++) {
    uint32_t row_base = L2_BASE + bank * L2_BANK_SIZE + 0x100u;
    for (uint32_t lane = 0; lane < 4u; lane++) {
      CHECK(check_rw_sizes(row_base + 4u * lane, 0xFFFFFFFFu) == 0);
    }
  }

  // ---- 3. Byte, halfword and word R/W on ALL 4 peripherals ----
  // Timer: MTIMECMP_HI first set high so partial writes to MTIMECMP_LO never trigger MTIP
  mmio_write32(TIMER_MTIMECMP_HI, 0x7FFFFFFFu);
  CHECK(check_rw_sizes(TIMER_MTIMECMP_LO, 0xFFFFFFFFu) == 0);
  timer_disarm();

  // DMA: channel 0 ADDR
  CHECK(check_rw_sizes(DMA_ADDR(DMA_CH_A), 0xFFFFFFFFu) == 0);
  mmio_write32(DMA_ADDR(DMA_CH_A), 0u);

  // Coprocessor: DIM_M, DIM_N, DIM_K (16-bit registers: low 2 bytes hold value, upper 2 read 0)
  mmio_write32(COP_DIM_M, 0x00001234u);
  *(volatile uint8_t *)(COP_DIM_M + 0u) = 0x78u;
  *(volatile uint8_t *)(COP_DIM_M + 1u) = 0x56u;
  CHECK(mmio_read32(COP_DIM_M) == 0x00005678u);
  CHECK(*(volatile uint8_t *)(COP_DIM_M + 0u) == 0x78u);
  CHECK(*(volatile uint8_t *)(COP_DIM_M + 1u) == 0x56u);
  *(volatile uint16_t *)(COP_DIM_N + 0u) = 0x0020u;
  CHECK(*(volatile uint16_t *)(COP_DIM_N + 0u) == 0x0020u);
  *(volatile uint16_t *)(COP_DIM_K + 0u) = 0x0040u;
  CHECK(mmio_read32(COP_DIM_K) == 0x00000040u);

  // GPIO: keep bit 31 clear so simulation does not terminate early
  CHECK(check_rw_sizes(GPIO_OUT, 0x7FFFFFFFu) == 0);
  gpio_write(0u);

  // ---- 4. SLVERR read & write on ALL 4 peripherals + DECERR + Unmapped ----
  static const uint32_t slverr_rd[] = {
    TIMER_BASE + 0x10u,
    DMA_BASE + 0x60u,
    COPROC_BASE + 0x14u,
    GPIO_BASE + 0x08u,
    GPIO_BASE + PERIPH_SIZE,  // DECERR in control window
    0x30000000u               // Unmapped (demux err)
  };
  static const uint32_t slverr_wr[] = {
    TIMER_BASE + 0x14u,
    DMA_BASE + 0x64u,
    COPROC_BASE + 0x18u,
    GPIO_IN,                  // RO register write -> SLVERR
    GPIO_BASE + 0x0Cu,        // unmapped GPIO offset -> SLVERR
    GPIO_BASE + PERIPH_SIZE,  // DECERR
    0x30000000u               // Unmapped
  };
  uint32_t exp_faults = 0;
  for (uint32_t i = 0; i < sizeof slverr_rd / sizeof slverr_rd[0]; i++) {
    (void)mmio_read32(slverr_rd[i]);
    CHECK(faults == ++exp_faults && last_cause == MCAUSE_LOAD_FAULT);
  }
  for (uint32_t i = 0; i < sizeof slverr_wr / sizeof slverr_wr[0]; i++) {
    mmio_write32(slverr_wr[i], 0x12345678u);
    CHECK(faults == ++exp_faults && last_cause == MCAUSE_STORE_FAULT);
  }

  // ---- 5. Direct consecutive target transitions (no intermediate stack D-TCM accesses!) ----
  // Covers: dtcm_l2, l2_dtcm, dtcm_periph, periph_dtcm, l2_periph, periph_l2, periph_periph.
  {
    dtcm_scratch[1] = 0x12345678u;
    mmio_write32(L2_BASE + 0x200u, 0x11112222u);
    mmio_write32(L2_BASE + L2_BANK_SIZE + 0x200u, 0x33334444u);
    register uint32_t p_dtcm  = (uint32_t)&dtcm_scratch[1];
    register uint32_t p_l2_0  = L2_BASE + 0x200u;
    register uint32_t p_l2_1  = L2_BASE + L2_BANK_SIZE + 0x200u;
    register uint32_t p_timer = TIMER_MTIME_LO;
    register uint32_t p_dma   = DMA_STATUS(0);
    register uint32_t p_cop   = COP_STATUS;
    register uint32_t p_gpio  = GPIO_OUT;
    uint32_t sink = 0;

    __asm__ volatile(
      "lw   t0, 0(%[dtcm])\n"   // D-TCM
      "lw   t1, 0(%[l20])\n"    // D-TCM -> L2
      "lw   t2, 0(%[dtcm])\n"   // L2 -> D-TCM
      "lw   t3, 0(%[tmr])\n"    // D-TCM -> Periph (Timer)
      "lw   t4, 0(%[dtcm])\n"   // Periph -> D-TCM
      "lw   t1, 0(%[l20])\n"    // D-TCM -> L2 (Bank 0)
      "lw   t2, 0(%[l21])\n"    // L2 Bank 0 -> L2 Bank 1
      "lw   t3, 0(%[tmr])\n"    // L2 -> Periph (Timer)
      "lw   t4, 0(%[dma])\n"    // Periph -> Periph (Timer -> DMA)
      "lw   t5, 0(%[cop])\n"    // Periph -> Periph (DMA -> Coproc)
      "lw   t6, 0(%[gpio])\n"   // Periph -> Periph (Coproc -> GPIO)
      "lw   t1, 0(%[l21])\n"    // Periph -> L2
      "lw   t4, 0(%[dma])\n"    // L2 -> Periph (DMA)
      "lw   t1, 0(%[l20])\n"    // Periph -> L2
      "lw   t5, 0(%[cop])\n"    // L2 -> Periph (Coproc)
      "lw   t1, 0(%[l20])\n"    // Periph -> L2
      "lw   t6, 0(%[gpio])\n"   // L2 -> Periph (GPIO)
      "lw   t1, 0(%[l20])\n"    // Periph -> L2
      "xor  %[out], t0, t1\n"
      "xor  %[out], %[out], t2\n"
      "xor  %[out], %[out], t3\n"
      "xor  %[out], %[out], t4\n"
      "xor  %[out], %[out], t5\n"
      "xor  %[out], %[out], t6\n"
      : [out] "=r"(sink)
      : [dtcm] "r"(p_dtcm), [l20] "r"(p_l2_0), [l21] "r"(p_l2_1),
        [tmr] "r"(p_timer), [dma] "r"(p_dma), [cop] "r"(p_cop), [gpio] "r"(p_gpio)
      : "t0", "t1", "t2", "t3", "t4", "t5", "t6", "memory"
    );
    (void)sink;
  }

  CHECK(faults == exp_faults);
  return 0;
}
