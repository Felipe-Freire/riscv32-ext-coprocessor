// DMA of soc_top (rtl/dma/README.md#registers): three channels, 0 (L2 -> A stream), 1 (L2 -> B
// stream), 2 (C stream -> L2), each moving CNT2 planes of CNT1 rows of LEN bytes.
#ifndef DMA_H
#define DMA_H

#include "soc.h"

#define DMA_CH_A 0u
#define DMA_CH_B 1u
#define DMA_CH_C 2u

#define DMA_REG(ch, off)  (DMA_BASE + 0x20u * (ch) + (off))
#define DMA_ADDR(ch)      DMA_REG(ch, 0x00u)
#define DMA_LEN(ch)       DMA_REG(ch, 0x04u)
#define DMA_CNT1(ch)      DMA_REG(ch, 0x08u)
#define DMA_STRIDE1(ch)   DMA_REG(ch, 0x0Cu)
#define DMA_CNT2(ch)      DMA_REG(ch, 0x10u)
#define DMA_STRIDE2(ch)   DMA_REG(ch, 0x14u)
#define DMA_CTRL(ch)      DMA_REG(ch, 0x18u)
#define DMA_STATUS(ch)    DMA_REG(ch, 0x1Cu)

#define DMA_CTRL_START    (1u << 0)
#define DMA_CTRL_IRQ_EN   (1u << 1)
#define DMA_STATUS_BUSY   (1u << 0)
#define DMA_STATUS_DONE   (1u << 1)   // W1C
#define DMA_STATUS_ERR    (1u << 2)   // W1C

static inline void dma_config(uint32_t ch, uint32_t addr, uint32_t len, uint32_t cnt1,
                              uint32_t stride1, uint32_t cnt2, uint32_t stride2) {
  mmio_write32(DMA_ADDR(ch), addr);
  mmio_write32(DMA_LEN(ch), len);
  mmio_write32(DMA_CNT1(ch), cnt1);
  mmio_write32(DMA_STRIDE1(ch), stride1);
  mmio_write32(DMA_CNT2(ch), cnt2);
  mmio_write32(DMA_STRIDE2(ch), stride2);
}

static inline void dma_start(uint32_t ch, int irq_en) {
  mmio_write32(DMA_CTRL(ch), DMA_CTRL_START | (irq_en ? DMA_CTRL_IRQ_EN : 0u));
}

static inline uint32_t dma_status(uint32_t ch) {
  return mmio_read32(DMA_STATUS(ch));
}

// Clears DONE and ERR (write one to clear).
static inline void dma_clear(uint32_t ch) {
  mmio_write32(DMA_STATUS(ch), DMA_STATUS_DONE | DMA_STATUS_ERR);
}

#endif  // DMA_H
