// One matrix multiplication on the coprocessor, for the soc programs (soc_matmul, soc_concurrent,
// soc_watchdog): checks of the dimensions, data generation, the run (sw/README.md#matrix-
// multiplication) with polling or interrupt, and a reference of C computed by the core.
//
// The core has no multiplier (rv32i), so the reference multiplies by quarter squares:
// a * b = qs[a + b] - qs[a - b], qs[x] = floor(x^2 / 4), exact for integers, from a 2 KiB table.
// A and B are read from a copy in the D-TCM when they fit, else from the L2.
#ifndef MATRIX_H
#define MATRIX_H

#include "coproc.h"
#include "trap.h"

// main() codes (0 is a pass).
#define MM_ERR_ARGS    1u         // dimensions the buffers or the coprocessor cannot take
#define MM_ERR_DMA     2u         // a DMA channel reported ERR
#define MM_ERR_COP     3u         // coprocessor STATUS other than DONE once the job ended
#define MM_ERR_IRQ     4u         // interrupts taken other than one per job
#define MM_ERR_TIMEOUT 5u         // the job did not end in MM_TIMEOUT cycles
#define MM_ERR_C       0x10000u   // + 1 + index (row * N + col) of the first wrong word of C

#define MM_TIMEOUT     (1u << 22)
#define MM_C_FILL      0xDEADBEEFu  // C before a job, so a word the job did not write shows

#define MM_COPY_MAX    16384u       // bytes of A and B copied to the D-TCM for the reference

static volatile uint32_t mm_irqs;          // external interrupts taken
static volatile uint32_t mm_end;           // channel 2 reported DONE or ERR, seen by mm_irq
static volatile uint32_t mm_dma_status[3]; // DMA STATUS bits seen since the start of the job

static int32_t mm_qs[512];                 // floor(x^2 / 4) at mm_qs[x + 256], x in [-256, 255]
static int8_t  mm_copy[MM_COPY_MAX];

// The dimensions one job can take: multiples of 8, the buffers of rtl/top/README.md and the
// 16-bit dimension registers.
static inline int mm_dims_ok(uint32_t m, uint32_t n, uint32_t k) {
  if (m == 0 || n == 0 || k == 0 || m % 8u || n % 8u || k % 8u) return 0;
  if (m > 0xFFFFu || n > 0xFFFFu || k > 0xFFFFu) return 0;
  return m * k <= L2_A_BUF_SIZE && k * n <= L2_B_BUF_SIZE && 4u * m * n <= L2_C_BUF_SIZE;
}

static inline uint32_t mm_rand(uint32_t *state) {
  uint32_t x = *state;
  x ^= x << 13;
  x ^= x >> 17;
  x ^= x << 5;
  *state = x;
  return x;
}

// One int8, with one value in four taken from the extremes -128, 127, 0, -1.
static inline uint8_t mm_rand_elem(uint32_t *state) {
  static const uint8_t extremes[4] = {0x80u, 0x7Fu, 0x00u, 0xFFu};
  uint32_t r = mm_rand(state);
  return ((r >> 8) & 3u) == 0u ? extremes[(r >> 10) & 3u] : (uint8_t)r;
}

// A and B random from seed. Each layout is a permutation of its buffer's first M*K (K*N) bytes, so
// filling those bytes in order fills every element; the stores are words.
static inline void mm_fill(uint32_t m, uint32_t n, uint32_t k, uint32_t seed) {
  uint32_t state = seed ? seed : 1u;
  for (uint32_t off = 0; off < m * k; off += 4u) {
    uint32_t w = 0;
    for (int b = 0; b < 4; b++) w |= (uint32_t)mm_rand_elem(&state) << (8 * b);
    mmio_write32(L2_A_BUF + off, w);
  }
  for (uint32_t off = 0; off < k * n; off += 4u) {
    uint32_t w = 0;
    for (int b = 0; b < 4; b++) w |= (uint32_t)mm_rand_elem(&state) << (8 * b);
    mmio_write32(L2_B_BUF + off, w);
  }
}

static inline void mm_fill_c(uint32_t m, uint32_t n, uint32_t value) {
  for (uint32_t off = 0; off < 4u * m * n; off += 4u) mmio_write32(L2_C_BUF + off, value);
}

// ---- Run ------------------------------------------------------------------------------------

// The part of an external interrupt handler for the end of a job: records and clears DONE and
// ERR of every channel (which drops irq_o) and the coprocessor's DONE.
static inline void mm_irq(void) {
  for (uint32_t ch = 0; ch < 3u; ch++) {
    uint32_t st = dma_status(ch);
    mm_dma_status[ch] |= st;
    if (st & (DMA_STATUS_DONE | DMA_STATUS_ERR)) dma_clear(ch);
  }
  if (mm_dma_status[DMA_CH_C] & (DMA_STATUS_DONE | DMA_STATUS_ERR)) mm_end = 1;
  mm_irqs++;
}

static inline void mm_start(uint32_t m, uint32_t n, uint32_t k, int irq) {
  for (uint32_t ch = 0; ch < 3u; ch++) mm_dma_status[ch] = 0;
  mm_end = 0;
  cop_matmul_start(m, n, k, irq);
}

// Waits for the end of the job started by mm_start, by polling or by the interrupt (with mm_irq
// in the handler), then checks that every channel ended without ERR and that the coprocessor
// reports DONE, and clears it. while_busy, if not null, runs between the polls.
static inline uint32_t mm_wait(int irq, void (*while_busy)(void)) {
  uint32_t t0 = read_mcycle();
  for (;;) {
    if (irq) {
      if (mm_end) break;
    } else {
      uint32_t st = dma_status(DMA_CH_C);
      if (st & (DMA_STATUS_DONE | DMA_STATUS_ERR)) break;
      if ((dma_status(DMA_CH_A) | dma_status(DMA_CH_B)) & DMA_STATUS_ERR) break;
    }
    if (while_busy) while_busy();
    if (read_mcycle() - t0 > MM_TIMEOUT) return MM_ERR_TIMEOUT;
  }
  if (!irq) {
    for (uint32_t ch = 0; ch < 3u; ch++) {
      uint32_t st = dma_status(ch);
      mm_dma_status[ch] |= st;
      dma_clear(ch);
    }
  }
  for (uint32_t ch = 0; ch < 3u; ch++) {
    if (mm_dma_status[ch] & DMA_STATUS_ERR) return MM_ERR_DMA;
    if (!(mm_dma_status[ch] & DMA_STATUS_DONE)) return MM_ERR_DMA;
  }
  if (mmio_read32(COP_STATUS) != COP_STATUS_DONE) return MM_ERR_COP;
  mmio_write32(COP_STATUS, COP_STATUS_DONE);
  return 0;
}

// ---- Reference ------------------------------------------------------------------------------

static inline void mm_qs_init(void) {
  int32_t sq = 256 * 256;  // x^2 at x = -256
  for (int32_t x = -256; x < 256; x++) {
    mm_qs[x + 256] = sq >> 2;
    sq += 2 * x + 1;
  }
}

static inline int32_t mm_mul8(int8_t a, int8_t b) {
  return mm_qs[(int32_t)a + (int32_t)b + 256] - mm_qs[(int32_t)a - (int32_t)b + 256];
}

static inline int32_t mm_ref(const int8_t *a, const int8_t *b, uint32_t row, uint32_t col,
                             uint32_t k) {
  // Both layouts put element kk + 1 of a row of A (a column of B) 8 bytes after element kk.
  uint32_t pa = cop_a_offset(row, 0, k), pb = cop_b_offset(0, col, k);
  int32_t  acc = 0;
  for (uint32_t kk = 0; kk < k; kk++, pa += 8u, pb += 8u) acc += mm_mul8(a[pa], b[pb]);
  return acc;
}

// C against the reference: every word when M*N <= max_words, else max_words words picked at
// random plus the first and the last. Returns 0 or MM_ERR_C + 1 + the index of a wrong word.
static inline uint32_t mm_check(uint32_t m, uint32_t n, uint32_t k, uint32_t max_words,
                                uint32_t seed) {
  const int8_t *a = (const int8_t *)L2_A_BUF;
  const int8_t *b = (const int8_t *)L2_B_BUF;
  uint32_t state = seed ? seed : 1u;
  mm_qs_init();
  if (m * k + k * n <= MM_COPY_MAX) {
    for (uint32_t off = 0; off < m * k; off += 4u) {
      *(uint32_t *)&mm_copy[off] = mmio_read32(L2_A_BUF + off);
    }
    for (uint32_t off = 0; off < k * n; off += 4u) {
      *(uint32_t *)&mm_copy[m * k + off] = mmio_read32(L2_B_BUF + off);
    }
    a = mm_copy;
    b = mm_copy + m * k;
  }
  uint32_t words = m * n <= max_words ? m * n : max_words + 2u;
  for (uint32_t w = 0; w < words; w++) {
    uint32_t idx;
    if (m * n <= max_words) {
      idx = w;
    } else if (w == 0) {
      idx = 0;
    } else if (w == 1) {
      idx = m * n - 1u;
    } else {
      idx = mm_rand(&state) % (m * n);
    }
    uint32_t row = idx / n, col = idx % n;
    int32_t got = (int32_t)mmio_read32(L2_C_BUF + cop_c_offset(row, col, n));
    if (got != mm_ref(a, b, row, col, k)) return MM_ERR_C + 1u + idx;
  }
  return 0;
}

#endif  // MATRIX_H
