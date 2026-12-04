// Mid-operation asynchronous reset and clean recovery on soc_top (SYS-10, COP-09, CORE-01;
// test soc_reset_test):
//   - A sentinel word in L2 Bank 0 (0x2000_7FF0, SRAM persists across reset) starts at 0.
//   - Pass 1 (pre-reset): checks reset values of peripherals, writes sentinel, asserts gpio_o[0],
//     starts a 24x24x32 matmul and spins while the UVM test asserts an asynchronous reset pulse.
//   - Pass 2 (post-reset): Boot ROM re-runs from 0x0000_0000, main() sees sentinel, verifies every
//     peripheral returned to its reset state, runs a clean 16x16x16 matmul by interrupt, checks C,
//     and finishes with code 0.
// Returns 0 or the failing CHECK index (check.h).
#include "check.h"
#include "gpio.h"
#include "matrix.h"
#include "timer.h"

#define RESET_SENTINEL_ADDR 0x20007FF0u
#define RESET_SENTINEL_VAL  0x52535431u  // "RST1"

static void TRAP_HANDLER handler(void) {
  uint32_t cause = CSR_READ(mcause);
  if (cause != MCAUSE_IRQ_EXTERNAL) trap_fail(cause);
  mm_irq();
}

static int check_reset_state(void) {
  if (mmio_read32(GPIO_OUT) != 0u) return 1;
  if (mmio_read32(COP_STATUS) != 0u) return 2;
  if (mmio_read32(COP_DIM_M) != 0u || mmio_read32(COP_DIM_N) != 0u || mmio_read32(COP_DIM_K) != 0u)
    return 3;
  for (uint32_t ch = 0; ch < 3u; ch++) {
    if (dma_status(ch) != 0u) return 4;
    if (mmio_read32(DMA_ADDR(ch)) != 0u || mmio_read32(DMA_LEN(ch)) != 0u) return 5;
  }
  if (mmio_read32(TIMER_MTIMECMP_LO) != 0xFFFFFFFFu ||
      mmio_read32(TIMER_MTIMECMP_HI) != 0xFFFFFFFFu) {
    return 6;
  }
  return 0;
}

int main(void) {
  uint32_t pass = mmio_read32(RESET_SENTINEL_ADDR);
  CHECK(check_reset_state() == 0);

  if (pass != RESET_SENTINEL_VAL) {
    // ---- Pass 1: start an active matmul so the testbench resets the SoC mid-operation ----
    mmio_write32(RESET_SENTINEL_ADDR, RESET_SENTINEL_VAL);
    mm_fill(24u, 24u, 32u, 0x13572468u);
    mm_fill_c(24u, 24u, MM_C_FILL);
    gpio_write(1u);   // observable marker (bit 31 stays 0)
    mm_start(24u, 24u, 32u, 0);
    // Spin until the testbench asserts asynchronous reset; timeout if it never comes.
    for (volatile uint32_t i = 0; i < 200000u; i++) {
    }
    return 99;
  }

  // ---- Pass 2: after asynchronous reset, verify clean interrupt-driven matmul ----
  trap_install(handler);
  irq_enable(MIE_MEIE);
  mm_fill(16u, 16u, 16u, 0x87654321u);
  mm_fill_c(16u, 16u, MM_C_FILL);
  mm_start(16u, 16u, 16u, 1);
  CHECK(mm_wait(1, 0) == 0u);
  irq_disable(MIE_MEIE);
  CHECK(mm_check(16u, 16u, 16u, 256u, 0x87654321u) == 0u);
  SOC_ARGS->result[0] = 1u;
  return 0;
}
