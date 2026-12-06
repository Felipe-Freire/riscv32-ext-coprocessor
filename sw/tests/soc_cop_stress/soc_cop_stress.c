// Coprocessor flow, shape grid, K-range (1, short, mid, long, max=65535), BUSY register access,
// early A/B streams, C backpressure, and multi-dimension back-to-back jobs on soc_top
// (SYS-12, SYS-13, COP-02..08; test soc_cop_stress_test).
//
// SOC_ARGS->mode bit 0 = run K=65535 (cp_k::max) using DMA 3D stride=0 repetition (255 x 257).
// Returns 0 or the failing CHECK index (check.h).
#include "check.h"
#include "matrix.h"

typedef struct {
  uint32_t m, n, k;
} dim_case_t;

// Covers the full 3x3 cx_tiles grid ({1, 2..4, >=5} x {1, 2..4, >=5}), all 4 shapes, and K bins
// (one=1, short_k=2..7, mid=8..64, long_k=65..65534) back to back with changing dimensions.
static const dim_case_t cases[] = {
  { 8u,  8u,   1u},   // one  x one,  ShapeSingle, k=one (odd 64-bit DMA beat!)
  { 8u,  8u,   3u},   // one  x one,  ShapeSingle, k=short_k (odd)
  { 8u,  8u,   4u},   // one  x one,  ShapeSingle, k=short_k (even)
  { 8u, 16u,   8u},   // one  x few,  ShapeRow,    k=mid
  {16u,  8u,  16u},   // few  x one,  ShapeColumn, k=mid
  {16u, 24u,   8u},   // few  x few,  ShapeGrid,   k=mid
  { 8u, 40u,   8u},   // one  x many, ShapeRow
  {40u,  8u,   8u},   // many x one,  ShapeColumn
  {16u, 40u,   8u},   // few  x many, ShapeGrid
  {40u, 16u,   8u},   // many x few,  ShapeGrid
  {40u, 40u,   8u},   // many x many, ShapeGrid
  { 8u,  8u, 128u},   // one  x one,  k=long_k with extremes
};

static uint32_t wait_polled_job(void) {
  return mm_wait(0, 0);
}

// Fill A (M x K) and B (K x N) using byte stores so odd K (8*K not multiple of 16) works cleanly.
static void fill_ab_general(uint32_t m, uint32_t n, uint32_t k, uint32_t seed) {
  uint32_t st = seed ? seed : 1u;
  volatile uint8_t *a = (volatile uint8_t *)L2_A_BUF;
  volatile uint8_t *b = (volatile uint8_t *)L2_B_BUF;
  uint32_t a_bytes = m * k;
  uint32_t b_bytes = k * n;
  for (uint32_t i = 0; i < a_bytes; i++) a[i] = mm_rand_elem(&st);
  // Zero-pad up to next 16-byte beat for odd K (LEN=8*K reads a full 128-bit beat).
  for (uint32_t i = a_bytes; (i & 15u) != 0u; i++) a[i] = 0u;
  for (uint32_t i = 0; i < b_bytes; i++) b[i] = mm_rand_elem(&st);
  for (uint32_t i = b_bytes; (i & 15u) != 0u; i++) b[i] = 0u;
}

static uint32_t check_c_exact(uint32_t m, uint32_t n, uint32_t k) {
  mm_qs_init();
  const int8_t *a = (const int8_t *)L2_A_BUF;
  const int8_t *b = (const int8_t *)L2_B_BUF;
  uint32_t step = (m * n > 256u) ? 7u : 1u;
  for (uint32_t idx = 0; idx < m * n; idx += step) {
    uint32_t r = idx / n, c = idx % n;
    int32_t got = (int32_t)mmio_read32(L2_C_BUF + cop_c_offset(r, c, n));
    if (got != mm_ref(a, b, r, c, k)) return idx + 1u;
  }
  // Always check last element too.
  {
    uint32_t r = m - 1u, c = n - 1u;
    int32_t got = (int32_t)mmio_read32(L2_C_BUF + cop_c_offset(r, c, n));
    if (got != mm_ref(a, b, r, c, k)) return m * n;
  }
  return 0u;
}

static void l2_contention_hammer(void) {
  // Continuously hit both L2 Bank 0 (reads contending with DMA Ch0/Ch1 AR) and Bank 1 (writes/reads
  // contending with DMA Ch2 AW/W/B) while the job runs.
  volatile uint32_t *b0 = (volatile uint32_t *)(L2_B_BUF + 0x2000u);
  volatile uint32_t *b1 = (volatile uint32_t *)(L2_C_BUF + 0x4000u);
  for (uint32_t i = 0; i < 16u; i++) {
    uint32_t v = b0[i & 7u];
    b1[i] = v ^ (0x5A5A0000u + i);
    (void)b1[i];
  }
}

int main(void) {
  uint32_t mode = 0;
  uint32_t seed = 0x20261203u;
  if (soc_args_valid()) {
    mode = SOC_ARGS->mode;
    if (SOC_ARGS->seed) seed = SOC_ARGS->seed;
  }

  // ---- 1. Back-to-back varied-dimension jobs covering full tile grid & K bins ----
  for (uint32_t i = 0; i < sizeof cases / sizeof cases[0]; i++) {
    uint32_t m = cases[i].m, n = cases[i].n, k = cases[i].k;
    fill_ab_general(m, n, k, seed + i * 31u);
    mm_fill_c(m, n, MM_C_FILL);
    mm_start(m, n, k, 0);
    CHECK(wait_polled_job() == 0u);
    CHECK(check_c_exact(m, n, k) == 0u);
  }

  // ---- 2. Early A/B streams: start DMA Ch0 & Ch1 BEFORE COP_CTRL.START (cp_early=1) ----
  {
    fill_ab_general(8u, 8u, 8u, seed ^ 0x1111u);
    mm_fill_c(8u, 8u, MM_C_FILL);
    mmio_write32(COP_DIM_M, 8u);
    mmio_write32(COP_DIM_N, 8u);
    mmio_write32(COP_DIM_K, 8u);
    dma_config(DMA_CH_C, L2_C_BUF, 256u, 1u, 0u, 1u, 0u);
    dma_config(DMA_CH_A, L2_A_BUF, 64u,  1u, 0u, 1u, 0u);
    dma_config(DMA_CH_B, L2_B_BUF, 64u,  1u, 0u, 1u, 0u);
    dma_start(DMA_CH_A, 0);
    dma_start(DMA_CH_B, 0);
    for (volatile uint32_t d = 0; d < 20u; d++) {
    }
    // Now start coprocessor and Ch2 after A and B beats are already queued in the CDC FIFOs.
    mmio_write32(COP_CTRL, COP_CTRL_START);
    dma_start(DMA_CH_C, 0);
    for (uint32_t ch = 0; ch < 3u; ch++) mm_dma_status[ch] = 0;
    CHECK(wait_polled_job() == 0u);
    CHECK(check_c_exact(8u, 8u, 8u) == 0u);
  }

  // ---- 2b. Asymmetric early A only (a_gaps=0, b_gaps>0) & early B only (a_gaps>0, b_gaps=0) ----
  {
    fill_ab_general(8u, 8u, 4u, seed ^ 0x1357u);
    mm_fill_c(8u, 8u, MM_C_FILL);
    mmio_write32(COP_DIM_M, 8u);
    mmio_write32(COP_DIM_N, 8u);
    mmio_write32(COP_DIM_K, 4u);
    dma_config(DMA_CH_C, L2_C_BUF, 256u, 1u, 0u, 1u, 0u);
    dma_config(DMA_CH_A, L2_A_BUF, 32u,  1u, 0u, 1u, 0u);
    dma_config(DMA_CH_B, L2_B_BUF, 32u,  1u, 0u, 1u, 0u);
    // Push all 4 A beats before COP_CTRL.START so A has 0 gaps while B arrives later with gaps.
    dma_start(DMA_CH_A, 0);
    while (dma_status(DMA_CH_A) & DMA_STATUS_BUSY) {
    }
    mmio_write32(COP_CTRL, COP_CTRL_START);
    for (volatile uint32_t d = 0; d < 12u; d++) {
    }
    dma_start(DMA_CH_C, 0);
    dma_start(DMA_CH_B, 0);
    for (uint32_t ch = 0; ch < 3u; ch++) mm_dma_status[ch] = 0;
    CHECK(wait_polled_job() == 0u);
    CHECK(check_c_exact(8u, 8u, 4u) == 0u);

    // Mirror: push all 4 B beats before COP_CTRL.START so B has 0 gaps while A arrives with gaps.
    fill_ab_general(8u, 8u, 4u, seed ^ 0x2468u);
    mm_fill_c(8u, 8u, MM_C_FILL);
    dma_start(DMA_CH_B, 0);
    while (dma_status(DMA_CH_B) & DMA_STATUS_BUSY) {
    }
    mmio_write32(COP_CTRL, COP_CTRL_START);
    for (volatile uint32_t d = 0; d < 12u; d++) {
    }
    dma_start(DMA_CH_C, 0);
    dma_start(DMA_CH_A, 0);
    for (uint32_t ch = 0; ch < 3u; ch++) mm_dma_status[ch] = 0;
    CHECK(wait_polled_job() == 0u);
    CHECK(check_c_exact(8u, 8u, 4u) == 0u);
  }

  // ---- 2c. Clamped zero dimensions (DIM_M=0, DIM_N=0, DIM_K=0 -> hardware clamps to 8x8x1) ----
  {
    fill_ab_general(8u, 8u, 1u, seed ^ 0x369Cu);
    mm_fill_c(8u, 8u, MM_C_FILL);
    mmio_write32(COP_DIM_M, 0u);
    mmio_write32(COP_DIM_N, 0u);
    mmio_write32(COP_DIM_K, 0u);
    mmio_write32(COP_CTRL, COP_CTRL_START);
    dma_config(DMA_CH_C, L2_C_BUF, 256u, 1u, 0u, 1u, 0u);
    dma_config(DMA_CH_A, L2_A_BUF, 8u,   1u, 0u, 1u, 0u);
    dma_config(DMA_CH_B, L2_B_BUF, 8u,   1u, 0u, 1u, 0u);
    dma_start(DMA_CH_C, 0);
    dma_start(DMA_CH_A, 0);
    dma_start(DMA_CH_B, 0);
    for (uint32_t ch = 0; ch < 3u; ch++) mm_dma_status[ch] = 0;
    CHECK(wait_polled_job() == 0u);
    CHECK(check_c_exact(8u, 8u, 1u) == 0u);
  }

  // ---- 3. Coprocessor register accesses & writes while BUSY (COP-02, cp_busy_regs=1) ----
  {
    fill_ab_general(16u, 16u, 32u, seed ^ 0x2222u);
    mm_fill_c(16u, 16u, MM_C_FILL);
    // Pre-initialize the Bank 0 scratch line read by l2_contention_hammer().
    for (uint32_t i = 0; i < 8u; i++) {
      mmio_write32(L2_B_BUF + 0x2000u + 4u * i, 0xA5A50000u ^ i);
    }
    mm_start(16u, 16u, 32u, 0);
    uint32_t saw_busy = 0;
    if (mmio_read32(COP_STATUS) & COP_STATUS_BUSY) {
      saw_busy = 1;
      CHECK(mmio_read32(COP_CTRL) == 0u);
      CHECK(mmio_read32(COP_DIM_M) == 16u);
      // Attempt to overwrite DIM_* and re-assert START while BUSY: must be ignored.
      mmio_write32(COP_DIM_M, 8u);
      mmio_write32(COP_DIM_N, 8u);
      mmio_write32(COP_DIM_K, 8u);
      mmio_write32(COP_CTRL, COP_CTRL_START);
    }
    CHECK(saw_busy == 1u);
    CHECK(mm_wait(0, l2_contention_hammer) == 0u);
    CHECK(mmio_read32(COP_DIM_M) == 16u);
    CHECK(mmio_read32(COP_DIM_N) == 16u);
    CHECK(mmio_read32(COP_DIM_K) == 32u);
    CHECK(check_c_exact(16u, 16u, 32u) == 0u);
  }

  // ---- 4. Optional BIG_K: K = 65535 (cp_k::max) using DMA 3D stride=0 (255 x 257 = 65535) ----
  if (mode & 1u) {
    static const int8_t a_vec[8] = {-128, 127, -1, 0, 1, -64, 63, 42};
    static const int8_t b_vec[8] = {-128, -128, 127, 0, -1, 32, -31, 17};
    volatile uint8_t *a = (volatile uint8_t *)L2_A_BUF;
    volatile uint8_t *b = (volatile uint8_t *)L2_B_BUF;
    for (uint32_t i = 0; i < 8u; i++) {
      a[i] = (uint8_t)a_vec[i];
      b[i] = (uint8_t)b_vec[i];
    }
    for (uint32_t i = 8u; i < 16u; i++) {
      a[i] = 0u;
      b[i] = 0u;
    }
    mm_fill_c(8u, 8u, MM_C_FILL);
    mmio_write32(COP_DIM_M, 8u);
    mmio_write32(COP_DIM_N, 8u);
    mmio_write32(COP_DIM_K, 65535u);
    mmio_write32(COP_CTRL, COP_CTRL_START);
    dma_config(DMA_CH_C, L2_C_BUF, 256u, 1u,   0u, 1u,   0u);
    dma_config(DMA_CH_A, L2_A_BUF, 8u,   255u, 0u, 257u, 0u);
    dma_config(DMA_CH_B, L2_B_BUF, 8u,   255u, 0u, 257u, 0u);
    dma_start(DMA_CH_C, 0);
    dma_start(DMA_CH_A, 0);
    dma_start(DMA_CH_B, 0);
    for (uint32_t ch = 0; ch < 3u; ch++) mm_dma_status[ch] = 0;
    CHECK(wait_polled_job() == 0u);
    for (uint32_t r = 0; r < 8u; r++) {
      for (uint32_t c = 0; c < 8u; c++) {
        int32_t prod = (int32_t)a_vec[r] * (int32_t)b_vec[c];
        int32_t exp  = prod * 65535;
        int32_t got  = (int32_t)mmio_read32(L2_C_BUF + 4u * (8u * r + c));
        CHECK(got == exp);
      }
    }
  }

  return 0;
}
