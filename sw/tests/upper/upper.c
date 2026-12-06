#include <stdint.h>
#include "check.h"

// Where the linker puts data and code: the flat RAM of the co-simulation platform
// (sw/common/linker.ld), or the D-TCM and the I-TCM of soc_top (sw/common/soc.ld).
#ifdef SOC_PLATFORM
#define DATA_LO 0x10010000u
#define DATA_HI 0x10018000u
#define CODE_LO 0x10000000u
#define CODE_HI 0x10008000u
#else
#define DATA_LO 0x80000000u
#define DATA_HI 0x80010000u
#define CODE_LO 0x80000000u
#define CODE_HI 0x80010000u
#endif

static volatile uint32_t slot;
static volatile uint32_t other;

static __attribute__((noinline)) uint32_t identity(uint32_t x) { return x; }

int main(void) {
  volatile uint32_t a = 0xDEADBEEFu;
  volatile uint32_t b = 0x7FFFF800u;
  volatile uint32_t c = 0x00000800u;
  volatile uint32_t d = 0xFFFFF7FFu;

  CHECK(a == 0xDEADBEEFu);
  CHECK(b == 0x7FFFF800u);
  CHECK(c == 0x00000800u);
  CHECK(d == 0xFFFFF7FFu);
  CHECK(identity(0x12345000u) == 0x12345000u);
  CHECK(identity(0xFFFFFFFFu) == 0xFFFFFFFFu);

  uint32_t addr = (uint32_t)&slot;
  CHECK(addr >= DATA_LO);
  CHECK(addr < DATA_HI);
  CHECK((addr & 3u) == 0u);
  CHECK((uint32_t)&other != addr);

  uint32_t fn = (uint32_t)(void *)identity;
  CHECK(fn >= CODE_LO);
  CHECK(fn < CODE_HI);

  slot = a;
  CHECK(slot == 0xDEADBEEFu);
  other = ~a;
  CHECK(other == 0x21524110u);
  CHECK((slot ^ other) == 0xFFFFFFFFu);

  return 0;
}
