// GPIO of soc_top (rtl/periph/README.md#gpio): 32 outputs, 32 synchronized inputs. crt0.S ends a
// run with GPIO_OUT = GPIO_DONE | code (0: pass).
#ifndef GPIO_H
#define GPIO_H

#include "soc.h"

#define GPIO_OUT  (GPIO_BASE + 0x00u)
#define GPIO_IN   (GPIO_BASE + 0x04u)
#define GPIO_DONE 0x80000000u

static inline void gpio_write(uint32_t value) {
  mmio_write32(GPIO_OUT, value);
}

static inline uint32_t gpio_read(void) {
  return mmio_read32(GPIO_IN);
}

#endif  // GPIO_H
