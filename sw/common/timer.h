// Machine timer of soc_top (rtl/periph/README.md#timer): 64-bit mtime and mtimecmp, MTIP while
// mtime >= mtimecmp.
#ifndef TIMER_H
#define TIMER_H

#include "soc.h"

#define TIMER_MTIME_LO    (TIMER_BASE + 0x00u)
#define TIMER_MTIME_HI    (TIMER_BASE + 0x04u)
#define TIMER_MTIMECMP_LO (TIMER_BASE + 0x08u)
#define TIMER_MTIMECMP_HI (TIMER_BASE + 0x0Cu)

// HI, LO, HI until both HI agree, so a rollover of the low half between the reads is not lost.
static inline uint64_t timer_read_mtime(void) {
  uint32_t hi, lo, hi2;
  do {
    hi  = mmio_read32(TIMER_MTIME_HI);
    lo  = mmio_read32(TIMER_MTIME_LO);
    hi2 = mmio_read32(TIMER_MTIME_HI);
  } while (hi != hi2);
  return ((uint64_t)hi << 32) | lo;
}

// LO to all ones first, so no intermediate value is below mtime and triggers the interrupt.
static inline void timer_write_mtimecmp(uint64_t value) {
  mmio_write32(TIMER_MTIMECMP_LO, 0xFFFFFFFFu);
  mmio_write32(TIMER_MTIMECMP_HI, (uint32_t)(value >> 32));
  mmio_write32(TIMER_MTIMECMP_LO, (uint32_t)value);
}

// MTIP off: mtimecmp at its maximum.
static inline void timer_disarm(void) {
  mmio_write32(TIMER_MTIMECMP_LO, 0xFFFFFFFFu);
  mmio_write32(TIMER_MTIMECMP_HI, 0xFFFFFFFFu);
}

#endif  // TIMER_H
