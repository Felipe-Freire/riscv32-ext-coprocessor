// Matrix coprocessor of soc_top (rtl/coproc/README.md#registers) and the DMA programming of one
// multiplication (sw/README.md#matrix-multiplication): C = A * B, A and B int8 in the panel
// layouts of rtl/coproc/README.md#matrix-layout, C int32 in 8x8 tiles.
#ifndef COPROC_H
#define COPROC_H

#include "dma.h"

#define COP_CTRL        (COPROC_BASE + 0x00u)
#define COP_STATUS      (COPROC_BASE + 0x04u)
#define COP_DIM_M       (COPROC_BASE + 0x08u)
#define COP_DIM_N       (COPROC_BASE + 0x0Cu)
#define COP_DIM_K       (COPROC_BASE + 0x10u)

#define COP_CTRL_START  (1u << 0)
#define COP_STATUS_BUSY (1u << 0)
#define COP_STATUS_DONE (1u << 1)   // W1C

// Byte offsets in the buffers (rtl/coproc/README.md#matrix-layout).
static inline uint32_t cop_a_offset(uint32_t row, uint32_t col, uint32_t k) {
  return 8u * k * (row / 8u) + 8u * col + row % 8u;
}
static inline uint32_t cop_b_offset(uint32_t row, uint32_t col, uint32_t k) {
  return 8u * k * (col / 8u) + 8u * row + col % 8u;
}
static inline uint32_t cop_c_offset(uint32_t row, uint32_t col, uint32_t n) {
  return 256u * ((row / 8u) * (n / 8u) + col / 8u) + 4u * (8u * (row % 8u) + col % 8u);
}

// Steps 1 and 2 of sw/README.md#matrix-multiplication: the coprocessor first, then the DMA,
// channel 2 (C) before 0 (A) and 1 (B). irq_en raises the external interrupt when channel 2 ends.
static inline void cop_matmul_start(uint32_t m, uint32_t n, uint32_t k, int irq_en) {
  uint32_t ti = m / 8u, tj = n / 8u;
  mmio_write32(COP_DIM_M, m);
  mmio_write32(COP_DIM_N, n);
  mmio_write32(COP_DIM_K, k);
  mmio_write32(COP_CTRL, COP_CTRL_START);
  dma_config(DMA_CH_C, L2_C_BUF, 4u * m * n, 1u, 0u, 1u, 0u);
  dma_config(DMA_CH_A, L2_A_BUF, 8u * k, tj, 0u, ti, 8u * k);
  dma_config(DMA_CH_B, L2_B_BUF, k * n, ti, 0u, 1u, 0u);
  dma_start(DMA_CH_C, irq_en);
  dma_start(DMA_CH_A, 0);
  dma_start(DMA_CH_B, 0);
}

#endif  // COPROC_H
