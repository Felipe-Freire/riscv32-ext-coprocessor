// Traps in the soc programs. The Boot ROM leaves mtvec on its own handler, which ends the run with
// FAIL (sw/boot/boot.S); a program that expects a trap installs its handler, written in C:
//
//   static void TRAP_HANDLER handler(void) { uint32_t cause = CSR_READ(mcause); ... }
//   trap_install(handler);
//
// TRAP_HANDLER saves every register the handler uses and returns with MRET. The core has no
// compressed instructions, so an exception handler that resumes after the faulting instruction
// writes mepc + 4.
#ifndef TRAP_H
#define TRAP_H

#include "gpio.h"

#define TRAP_HANDLER __attribute__((interrupt("machine"), aligned(4)))

#define MSTATUS_MIE (1u << 3)
#define MSTATUS_MPIE (1u << 7)
#define MIE_MTIE    (1u << 7)
#define MIE_MEIE    (1u << 11)
#define MIP_MTIP    (1u << 7)
#define MIP_MEIP    (1u << 11)

// FAIL code of a trap nobody expected, the encoding of the Boot ROM handler:
// 0x8000_0000 | 0x0BAD_0000 | interrupt << 15 | mcause[14:0] (rtl/top/README.md#test-protocol).
#define TRAP_FAIL_CODE(cause) \
  (GPIO_DONE | 0x0BAD0000u | (((cause) >> 31) << 15) | ((cause) & 0x7FFFu))

static inline void trap_install(void (*handler)(void)) {
  CSR_WRITE(mtvec, (uint32_t)handler);
}

static inline void irq_enable(uint32_t mie_bits) {
  CSR_SET(mie, mie_bits);
  CSR_SET(mstatus, MSTATUS_MIE);
}

static inline void irq_disable(uint32_t mie_bits) {
  CSR_CLEAR(mstatus, MSTATUS_MIE);
  CSR_CLEAR(mie, mie_bits);
}

// Ends the run from a handler that met a trap it does not handle.
static inline void __attribute__((noreturn)) trap_fail(uint32_t cause) {
  gpio_write(TRAP_FAIL_CODE(cause));
  for (;;) {
  }
}

#endif  // TRAP_H
