// What the Boot ROM leaves for the program (SYS-01; test soc_boot of verif/uvm/top): mtvec on the
// ROM's handler, interrupts off, the stack in the D-TCM, and the loaded .rodata and .data, with
// .bss zeroed by crt0. With SOC_ARGS mode = 1 it then raises an ECALL, which only the ROM handles:
// the run must end with its FAIL code, 0x8BAD_000B (sw/boot/boot.S).
// Returns 0 or the number of the check that failed (check.h).
#include "check.h"
#include "trap.h"

static const uint32_t table[4] = {0x01234567u, 0x89ABCDEFu, 0xFEDCBA98u, 0x76543210u};
static uint32_t data_word = 0x600DF00Du;
static uint32_t bss_word;

int main(void) {
  uint32_t sp;
  __asm__ volatile("mv %0, sp" : "=r"(sp));
  uint32_t mtvec = CSR_READ(mtvec);

  CHECK(mtvec > BOOT_ROM_BASE && mtvec < BOOT_ROM_BASE + BOOT_ROM_SIZE);
  CHECK((CSR_READ(mstatus) & MSTATUS_MIE) == 0);
  CHECK(CSR_READ(mie) == 0);
  CHECK(sp > DTCM_BASE && sp <= DTCM_BASE + DTCM_SIZE);
  CHECK((uint32_t)&table[0] >= DTCM_BASE && (uint32_t)&table[0] < DTCM_BASE + DTCM_SIZE);

  volatile uint32_t i = 0;
  uint32_t sum = 0;
  for (i = 0; i < 4u; i++) sum ^= table[i];
  CHECK(sum == (0x01234567u ^ 0x89ABCDEFu ^ 0xFEDCBA98u ^ 0x76543210u));
  CHECK(*(volatile uint32_t *)&data_word == 0x600DF00Du);
  CHECK(*(volatile uint32_t *)&bss_word == 0u);

  if (soc_args_valid() && SOC_ARGS->mode == 1u) {
    __asm__ volatile("ecall");
    return 100;   // never: the ROM handler does not return
  }
  return 0;
}
