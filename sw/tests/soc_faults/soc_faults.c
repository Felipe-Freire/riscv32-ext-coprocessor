// Access faults of soc_top (BUS-01, BUS-03, CORE traps on the SoC; test soc_faults of
// verif/uvm/top): every kind of address the core can get wrong, and the cause each must raise.
//
//   - fetch outside the Boot ROM and the I-TCM (D-TCM, L2, peripherals, past the I-TCM): mcause 1;
//   - load (5) and store (7) to an address in no window, the Boot ROM and the I-TCM included
//     (the data port reaches neither);
//   - load and store in the control window where no peripheral is (DECERR);
//   - load and store a peripheral rejects (SLVERR): timer outside its registers, GPIO_IN written;
// with mepc at the faulting instruction, no register written by a faulting load, and the target of
// a rejected store unchanged. Returns 0 or the number of the check that failed (check.h).
#include "check.h"
#include "gpio.h"
#include "timer.h"
#include "trap.h"

uint32_t probe_load(uint32_t addr);
int32_t  probe_load_b(uint32_t addr);
void     probe_store(uint32_t addr, uint32_t value);
void     probe_store_b(uint32_t addr, uint32_t value);
void     probe_fetch(uint32_t addr);

volatile uint32_t fault_resume;   // set by probe_fetch
static volatile uint32_t last_cause, last_mepc, traps;

static void TRAP_HANDLER handler(void) {
  uint32_t cause = CSR_READ(mcause);
  uint32_t mepc  = CSR_READ(mepc);
  if (cause & 0x80000000u) trap_fail(cause);
  last_cause = cause;
  last_mepc  = mepc;
  traps++;
  if (fault_resume) {
    CSR_WRITE(mepc, fault_resume);
    fault_resume = 0;
  } else {
    CSR_WRITE(mepc, mepc + 4u);
  }
}

static const uint32_t no_window[] = {
  BOOT_ROM_BASE,                    // Boot ROM: fetch only
  BOOT_ROM_BASE + 0x0FFCu,
  BOOT_ROM_BASE + BOOT_ROM_SIZE,    // past it
  ITCM_BASE,                        // I-TCM: fetch only
  ITCM_BASE + ITCM_SIZE - 4u,
  ITCM_BASE + ITCM_SIZE,            // between the TCMs
  DTCM_BASE + DTCM_SIZE,            // past the D-TCM
  L2_BASE - 4u,
  L2_BASE + L2_SIZE,                // past the L2
  0x30000000u,
  0x50000000u,                      // past the control window
  0xFFFFFFFCu,
};

static const uint32_t no_fetch[] = {
  DTCM_BASE, L2_BASE, L2_BASE + L2_BANK_SIZE, TIMER_BASE, GPIO_BASE, ITCM_BASE + ITCM_SIZE,
  0x30000000u,
};

static const uint32_t decerr[] = {GPIO_BASE + PERIPH_SIZE, 0x40010000u, 0x4FFFFFFCu};

#define EXPECT(cause, at) (traps == ++expected && last_cause == (cause) && last_mepc == (at))

int main(void) {
  uint32_t expected = 0;
  trap_install(handler);

  // Load and store with no target.
  for (uint32_t i = 0; i < sizeof no_window / sizeof no_window[0]; i++) {
    uint32_t a = no_window[i];
    CHECK(probe_load(a) == a);
    CHECK(EXPECT(MCAUSE_LOAD_FAULT, (uint32_t)probe_load));
    CHECK(probe_load_b(a + 1u) == (int32_t)(a + 1u));
    CHECK(EXPECT(MCAUSE_LOAD_FAULT, (uint32_t)probe_load_b));
    probe_store(a, 0xDEADBEEFu);
    CHECK(EXPECT(MCAUSE_STORE_FAULT, (uint32_t)probe_store));
    probe_store_b(a + 3u, 0x5Au);
    CHECK(EXPECT(MCAUSE_STORE_FAULT, (uint32_t)probe_store_b));
  }

  // DECERR in the control window.
  for (uint32_t i = 0; i < sizeof decerr / sizeof decerr[0]; i++) {
    CHECK(probe_load(decerr[i]) == decerr[i]);
    CHECK(EXPECT(MCAUSE_LOAD_FAULT, (uint32_t)probe_load));
    probe_store(decerr[i], 0x12345678u);
    CHECK(EXPECT(MCAUSE_STORE_FAULT, (uint32_t)probe_store));
  }

  // SLVERR: the timer outside its four registers, GPIO_IN written. The targets keep their value.
  gpio_write(0x00C0FFEEu);
  CHECK(probe_load(TIMER_BASE + 0x10u) == TIMER_BASE + 0x10u);
  CHECK(EXPECT(MCAUSE_LOAD_FAULT, (uint32_t)probe_load));
  probe_store(TIMER_BASE + 0xFFCu, 0u);
  CHECK(EXPECT(MCAUSE_STORE_FAULT, (uint32_t)probe_store));
  probe_store(GPIO_IN, 0x7FFFFFFFu);
  CHECK(EXPECT(MCAUSE_STORE_FAULT, (uint32_t)probe_store));
  probe_store_b(GPIO_IN + 2u, 0x11u);
  CHECK(EXPECT(MCAUSE_STORE_FAULT, (uint32_t)probe_store_b));
  CHECK(mmio_read32(GPIO_OUT) == 0x00C0FFEEu);
  CHECK(traps == expected);           // the accesses that are legal took no trap

  // Fetch faults, mepc at the target.
  for (uint32_t i = 0; i < sizeof no_fetch / sizeof no_fetch[0]; i++) {
    probe_fetch(no_fetch[i]);
    CHECK(EXPECT(MCAUSE_FETCH_FAULT, no_fetch[i]));
  }

  // The legal accesses still work after all that.
  mmio_write32(L2_BASE, 0xA5A5F00Du);
  CHECK(mmio_read32(L2_BASE) == 0xA5A5F00Du);
  CHECK(traps == expected);
  gpio_write(0);
  return 0;
}
