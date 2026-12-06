// GPIO from the core (test soc_gpio of verif/uvm/top). The testbenches of soc_top loop gpio_o back
// to gpio_i inverted (rtl/top/README.md#test-protocol), so what the program writes it reads back,
// inverted, two cycles of synchronization later.
//   - GPIO_OUT written and read back with word, halfword and byte stores (lanes of the AXI4-Lite
//     bridge), with bit 31 always 0: it ends the run;
//   - GPIO_IN equal to ~GPIO_OUT;
//   - SLVERR: a store to GPIO_IN, a load past the registers, with GPIO_OUT unchanged.
// Returns 0 or the number of the check that failed (check.h).
#include "check.h"
#include "gpio.h"
#include "trap.h"

static volatile uint32_t last_cause, traps;

static void TRAP_HANDLER handler(void) {
  uint32_t cause = CSR_READ(mcause);
  if (cause & 0x80000000u) trap_fail(cause);
  last_cause = cause;
  traps++;
  CSR_WRITE(mepc, CSR_READ(mepc) + 4u);
}

static const uint32_t patterns[] = {
  0x00000000u, 0x7FFFFFFFu, 0x55555555u, 0x2AAAAAAAu, 0x00000001u, 0x40000000u, 0x12345678u,
  0x7F00FF00u,
};

// GPIO_IN once it shows ~out, or after 16 reads.
static uint32_t read_back(uint32_t out) {
  uint32_t in = 0;
  for (int i = 0; i < 16; i++) {
    in = gpio_read();
    if (in == ~out) break;
  }
  return in;
}

int main(void) {
  trap_install(handler);

  for (uint32_t i = 0; i < sizeof patterns / sizeof patterns[0]; i++) {
    gpio_write(patterns[i]);
    CHECK(mmio_read32(GPIO_OUT) == patterns[i]);
    CHECK(read_back(patterns[i]) == ~patterns[i]);
  }

  gpio_write(0x01234567u);
  *(volatile uint8_t *)(GPIO_OUT + 2u) = 0xA5u;
  CHECK(mmio_read32(GPIO_OUT) == 0x01A54567u);
  *(volatile uint16_t *)(GPIO_OUT + 0u) = 0xBEEFu;
  CHECK(mmio_read32(GPIO_OUT) == 0x01A5BEEFu);
  *(volatile uint8_t *)(GPIO_OUT + 3u) = 0x7Eu;
  CHECK(mmio_read32(GPIO_OUT) == 0x7EA5BEEFu);
  CHECK(*(volatile uint8_t *)(GPIO_OUT + 1u) == 0xBEu);
  CHECK(*(volatile uint16_t *)(GPIO_OUT + 2u) == 0x7EA5u);
  CHECK(read_back(0x7EA5BEEFu) == ~0x7EA5BEEFu);

  mmio_write32(GPIO_IN, 0u);
  CHECK(traps == 1u && last_cause == MCAUSE_STORE_FAULT);
  (void)mmio_read32(GPIO_BASE + 0x8u);
  CHECK(traps == 2u && last_cause == MCAUSE_LOAD_FAULT);
  CHECK(mmio_read32(GPIO_OUT) == 0x7EA5BEEFu);

  gpio_write(0);
  return 0;
}
