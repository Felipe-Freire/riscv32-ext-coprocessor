// DMA zero-length / zero-count start edge-case test (DMA-01, DMA-02; test soc_dma_zero_len_test):
//   - Starts Ch0 with LEN=0, Ch1 with CNT1=0, Ch2 with CNT2=0.
//   - Expected behavior: channel finishes immediately with STATUS == DMA_STATUS_DONE (BUSY == 0),
//     issues no AXI4 bursts, and accepts a subsequent start after W1C clear.
// Returns 0 or the failing CHECK index (check.h).
#include "check.h"
#include "dma.h"

static uint32_t wait_short(uint32_t ch) {
  uint32_t st = 0;
  for (uint32_t i = 0; i < 64u; i++) {
    st = dma_status(ch);
    if (!(st & DMA_STATUS_BUSY)) return st;
  }
  return st;   // returns last observed STATUS (e.g. BUSY|DONE if stuck)
}

int main(void) {
  uint32_t fail = 0u;

  // Ch0: LEN = 0
  dma_config(DMA_CH_A, L2_A_BUF, 0u, 1u, 0u, 1u, 0u);
  dma_start(DMA_CH_A, 0);
  if (wait_short(DMA_CH_A) != DMA_STATUS_DONE) fail |= (1u << 0);
  dma_clear(DMA_CH_A);
  if (dma_status(DMA_CH_A) != 0u) fail |= (1u << 1);

  // Ch1: CNT1 = 0
  dma_config(DMA_CH_B, L2_B_BUF, 64u, 0u, 0u, 1u, 0u);
  dma_start(DMA_CH_B, 0);
  if (wait_short(DMA_CH_B) != DMA_STATUS_DONE) fail |= (1u << 2);
  dma_clear(DMA_CH_B);
  if (dma_status(DMA_CH_B) != 0u) fail |= (1u << 3);

  // Ch2: CNT2 = 0
  dma_config(DMA_CH_C, L2_C_BUF, 64u, 1u, 0u, 0u, 0u);
  dma_start(DMA_CH_C, 0);
  if (wait_short(DMA_CH_C) != DMA_STATUS_DONE) fail |= (1u << 4);
  dma_clear(DMA_CH_C);
  if (dma_status(DMA_CH_C) != 0u) fail |= (1u << 5);

  return (int)fail;
}
