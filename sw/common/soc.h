// Memory map of soc_top (rtl/top/README.md#memory-map, rtl/common/soc_pkg.sv) and the MMIO
// accessors the peripheral headers use. Programs built with PLATFORM=soc (sw/sw.mk) include it, or
// one of timer.h, dma.h, coproc.h, gpio.h, which include it.
#ifndef SOC_H
#define SOC_H

#include <stdint.h>

#define BOOT_ROM_BASE 0x00000000u
#define BOOT_ROM_SIZE 0x00001000u
#define ITCM_BASE     0x10000000u
#define ITCM_SIZE     0x00008000u
#define DTCM_BASE     0x10010000u
#define DTCM_SIZE     0x00008000u
#define L2_BASE       0x20000000u
#define L2_SIZE       0x00010000u
#define L2_BANK_SIZE  0x00008000u
#define TIMER_BASE    0x40000000u
#define DMA_BASE      0x40001000u
#define COPROC_BASE   0x40002000u
#define GPIO_BASE     0x40003000u
#define PERIPH_SIZE   0x00001000u

// Matrix buffers in L2 (rtl/top/README.md#matrix-buffers-in-l2).
#define L2_A_BUF      0x20000000u   // A, M x K int8, 16 KiB, bank 0
#define L2_B_BUF      0x20004000u   // B, K x N int8, 16 KiB, bank 0
#define L2_C_BUF      0x20008000u   // C, M x N int32, 32 KiB, bank 1
#define L2_A_BUF_SIZE 0x00004000u
#define L2_B_BUF_SIZE 0x00004000u
#define L2_C_BUF_SIZE 0x00008000u

// mcause values (rtl/core/README.md#traps).
#define MCAUSE_FETCH_FAULT  1u
#define MCAUSE_ILLEGAL      2u
#define MCAUSE_LOAD_FAULT   5u
#define MCAUSE_STORE_FAULT  7u
#define MCAUSE_IRQ_TIMER    0x80000007u
#define MCAUSE_IRQ_EXTERNAL 0x8000000Bu

static inline void mmio_write32(uint32_t addr, uint32_t value) {
  *(volatile uint32_t *)addr = value;
}

static inline uint32_t mmio_read32(uint32_t addr) {
  return *(volatile uint32_t *)addr;
}

static inline uint32_t read_mcycle(void) {
  uint32_t value;
  __asm__ volatile("csrr %0, mcycle" : "=r"(value));
  return value;
}

// Parameters the testbench writes into the first 64 bytes of the D-TCM before reset (.args in
// sw/common/soc.ld), and results the program leaves there for it: what a run of a generic program
// does is chosen by the UVM test (verif/uvm/top). A program that needs none ignores the block, and
// without SOC_ARGS_MAGIC the programs fall back to their defaults, so each also runs alone.
typedef struct {
  uint32_t magic;      // SOC_ARGS_MAGIC when the testbench wrote the block
  uint32_t m, n, k;    // matrix dimensions
  uint32_t mode;       // SOC_MODE_* bits, or program specific
  uint32_t seed;       // data of a program that generates its own
  uint32_t arg[6];     // program specific
  uint32_t result[4];  // written by the program: result[0] cycles of the measured part
} soc_args_t;

#define SOC_ARGS       ((volatile soc_args_t *)DTCM_BASE)
#define SOC_ARGS_MAGIC 0x50524F47u   // "PROG"

static inline int soc_args_valid(void) {
  return SOC_ARGS->magic == SOC_ARGS_MAGIC;
}

// mode bits of the matrix programs (soc_matmul, soc_concurrent, soc_watchdog).
#define SOC_MODE_IRQ   (1u << 0)   // wait for the end of the job by interrupt, not by polling
#define SOC_MODE_CHECK (1u << 1)   // the core checks C against its own reference
#define SOC_MODE_FILL  (1u << 2)   // the core writes A and B (from seed); else the testbench did

// CSR access by name.
#define CSR_READ(csr)                                          \
  ({                                                           \
    uint32_t v_;                                               \
    __asm__ volatile("csrr %0, " #csr : "=r"(v_));             \
    v_;                                                        \
  })
#define CSR_WRITE(csr, v) __asm__ volatile("csrw " #csr ", %0" ::"r"((uint32_t)(v)))
#define CSR_SET(csr, v)   __asm__ volatile("csrs " #csr ", %0" ::"r"((uint32_t)(v)))
#define CSR_CLEAR(csr, v) __asm__ volatile("csrc " #csr ", %0" ::"r"((uint32_t)(v)))

#endif  // SOC_H
