// The machine timer from the core (TMR-01, TMR-02, CORE-20; test soc_timer of verif/uvm/top):
//   1. mtime counts clk_i cycles, as mcycle does;
//   2. the 64-bit read across a rollover of the low half;
//   3. mip.MTIP set once mtime >= mtimecmp, cleared by a larger mtimecmp, interrupts off;
//   4. the interrupt: mcause 0x8000_0007, mepc in the program, MIE back after MRET;
//   5. mtimecmp moved below its old value in the safe order: no spurious interrupt.
// Returns 0 or the number of the check that failed (check.h).
#include "check.h"
#include "timer.h"
#include "trap.h"

#define SPIN_MAX 2000u

static volatile uint32_t irqs, irq_mepc, irq_cause;

static void TRAP_HANDLER handler(void) {
  irq_cause = CSR_READ(mcause);
  if (irq_cause != MCAUSE_IRQ_TIMER) trap_fail(irq_cause);
  irq_mepc = CSR_READ(mepc);
  irqs++;
  timer_disarm();
}

static int mtip(void) {
  return (CSR_READ(mip) & MIP_MTIP) != 0;
}

int main(void) {
  trap_install(handler);

  // 1. Counting: mtime and mcycle advance alike.
  uint32_t c0 = read_mcycle();
  uint64_t t0 = timer_read_mtime();
  for (volatile uint32_t i = 0; i < 200u; i++) {
  }
  uint64_t t1 = timer_read_mtime();
  uint32_t c1 = read_mcycle();
  CHECK(t1 > t0);
  int32_t diff = (int32_t)((uint32_t)(t1 - t0) - (c1 - c0));
  CHECK(diff > -64 && diff < 64);

  // 2. Rollover of MTIME_LO.
  mmio_write32(TIMER_MTIME_HI, 0u);
  mmio_write32(TIMER_MTIME_LO, 0xFFFFFF00u);
  uint64_t prev = timer_read_mtime(), now = prev;
  uint32_t spins = 0;
  while ((now >> 32) == 0 && spins++ < SPIN_MAX) {
    now = timer_read_mtime();
    CHECK(now > prev);
    prev = now;
  }
  CHECK((now >> 32) == 1u && (uint32_t)now < 0x1000u);

  // 3. MTIP with the interrupt off.
  CHECK(!mtip());
  uint64_t cmp = timer_read_mtime() + 200u;
  timer_write_mtimecmp(cmp);
  spins = 0;
  while (!mtip() && spins++ < SPIN_MAX) {
  }
  CHECK(mtip());
  CHECK(timer_read_mtime() >= cmp);
  timer_write_mtimecmp(timer_read_mtime() + 0x100000u);
  (void)mmio_read32(TIMER_MTIME_LO);   // irq_o follows mtimecmp a cycle later
  CHECK(!mtip());
  CHECK(irqs == 0);

  // 4. The interrupt.
  irq_enable(MIE_MTIE);
  timer_write_mtimecmp(timer_read_mtime() + 300u);
  volatile uint32_t loops = 0;
  while (irqs == 0 && loops < 100000u) loops++;
  CHECK(irqs == 1u);
  CHECK(irq_cause == MCAUSE_IRQ_TIMER);
  CHECK(irq_mepc >= ITCM_BASE && irq_mepc < ITCM_BASE + ITCM_SIZE);
  CHECK(loops > 0);
  CHECK(CSR_READ(mstatus) & MSTATUS_MIE);
  CHECK(!mtip());

  // 5. From mtimecmp = {HI + 1, 0} to {HI, LO + far}: written HI first, it would pass through
  //    {HI, 0} <= mtime and interrupt; LO = all ones first does not.
  now = timer_read_mtime();
  mmio_write32(TIMER_MTIMECMP_LO, 0u);
  mmio_write32(TIMER_MTIMECMP_HI, (uint32_t)(now >> 32) + 1u);
  timer_write_mtimecmp(now + 50000u);
  for (volatile uint32_t i = 0; i < 50u; i++) {
  }
  CHECK(irqs == 1u);
  timer_disarm();
  irq_disable(MIE_MTIE);
  return 0;
}
