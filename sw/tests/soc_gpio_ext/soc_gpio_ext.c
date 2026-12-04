// Asynchronous external GPIO input stimulus test on soc_top (SYS-14, GPIO-01, GPIO-02;
// test soc_gpio_ext_test with top_gpio_ext_stim):
//   - Testbench drives gpio_i actively (gpio_drive=1) instead of inverted loopback.
//   - Software checks the initial external value, then steps gpio_o[7:0] = 1..12; on each step
//     the testbench drives the corresponding pattern off-clock to stress the 2-FF synchronizer,
//     and software confirms GPIO_IN stabilizes to the exact pattern.
// Returns 0 or the failing CHECK index (check.h).
#include "check.h"
#include "gpio.h"

static const uint32_t expected_patterns[12] = {
  0x00000000u,
  0xFFFFFFFFu,
  0xA5A55A5Au,
  0x5A5AA5A5u,
  0x00000001u,
  0x80000000u,
  0x01234567u,
  0x89ABCDEFu,
  0xF0F00F0Fu,
  0x0F0FF0F0u,
  0xDEADBEEFu,
  0xCAFEBABEu,
};

static uint32_t wait_gpio_in(uint32_t target) {
  uint32_t v = 0;
  for (uint32_t i = 0; i < 64u; i++) {
    v = gpio_read();
    if (v == target) return v;
  }
  return v;
}

int main(void) {
  // Check initial driven value on gpio_i.
  CHECK(wait_gpio_in(0x13579BDFu) == 0x13579BDFu);

  for (uint32_t i = 0; i < 12u; i++) {
    gpio_write(i + 1u);   // bit 31 = 0; signals step i+1 to top_gpio_ext_stim
    CHECK(mmio_read32(GPIO_OUT) == (i + 1u));
    CHECK(wait_gpio_in(expected_patterns[i]) == expected_patterns[i]);
    // Read twice consecutively to confirm stability after 2-FF synchronization.
    CHECK(gpio_read() == expected_patterns[i]);
  }

  gpio_write(0u);
  return 0;
}
