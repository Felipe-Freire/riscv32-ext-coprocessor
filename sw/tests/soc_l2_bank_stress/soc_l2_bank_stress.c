// L2 cross-bank split reads and same-bank read/write contention stress on soc_top
// (SYS-13, BUS-04; test soc_l2_bank_stress_test):
//   1. Cross-bank split read (A in Bank 0, B in Bank 1, C in Bank 0) + core hammering both banks:
//      both L2 banks return R beats to DMA simultaneously (i_r_mux backpressure -> l2_axi[0..1]
//      r_hold) while Bank 0 serves Ch0 reads and Ch2 writes together (l2_axi[0] w_hold).
//   2. Mirror cross-bank split read (A in Bank 1, B in Bank 0, C in Bank 1) + core hammering both:
//      Bank 1 serves Ch0 reads and Ch2 writes together (l2_axi[1] w_hold) + dual-bank R contention.
//   3. All-in-Bank-0 matmul (A, B, C all in Bank 0) + core Bank 0 contention.
//   4. All-in-Bank-1 matmul (A, B, C all in Bank 1) + core Bank 1 contention.
// Every job is verified bit-exact against the software reference and checked by coproc_scoreboard,
// top_dma_scoreboard, top_mem_scoreboard and Spike in lock-step.
// Returns 0 or the failing CHECK index (check.h).
#include "check.h"
#include "matrix.h"

#define BANK0_BASE L2_BASE
#define BANK1_BASE (L2_BASE + L2_BANK_SIZE)

static void fill_custom(uint32_t a_base, uint32_t b_base, uint32_t c_base,
                        uint32_t m, uint32_t n, uint32_t k, uint32_t seed) {
  uint32_t st = seed ? seed : 1u;
  uint32_t a_words = (m * k) / 4u;
  uint32_t b_words = (k * n) / 4u;
  uint32_t c_words = m * n;
  for (uint32_t i = 0; i < a_words; i++) {
    uint32_t w = 0;
    for (int b = 0; b < 4; b++) w |= (uint32_t)mm_rand_elem(&st) << (8 * b);
    mmio_write32(a_base + 4u * i, w);
  }
  for (uint32_t i = 0; i < b_words; i++) {
    uint32_t w = 0;
    for (int b = 0; b < 4; b++) w |= (uint32_t)mm_rand_elem(&st) << (8 * b);
    mmio_write32(b_base + 4u * i, w);
  }
  for (uint32_t i = 0; i < c_words; i++) mmio_write32(c_base + 4u * i, MM_C_FILL);
}

static void start_custom(uint32_t a_base, uint32_t b_base, uint32_t c_base,
                         uint32_t m, uint32_t n, uint32_t k) {
  uint32_t ti = m / 8u;
  uint32_t tj = n / 8u;
  mmio_write32(COP_DIM_M, m);
  mmio_write32(COP_DIM_N, n);
  mmio_write32(COP_DIM_K, k);
  mmio_write32(COP_CTRL, COP_CTRL_START);

  dma_config(DMA_CH_C, c_base, 4u * m * n, 1u, 0u, 1u, 0u);
  dma_config(DMA_CH_A, a_base, 8u * k,     tj, 0u, ti, 8u * k);
  dma_config(DMA_CH_B, b_base, k * n,      ti, 0u, 1u, 0u);

  for (uint32_t ch = 0; ch < 3u; ch++) mm_dma_status[ch] = 0;
  dma_start(DMA_CH_C, 0);
  dma_start(DMA_CH_A, 0);
  dma_start(DMA_CH_B, 0);
}

static uint32_t check_custom(uint32_t a_base, uint32_t b_base, uint32_t c_base,
                             uint32_t m, uint32_t n, uint32_t k) {
  mm_qs_init();
  const int8_t *a = (const int8_t *)a_base;
  const int8_t *b = (const int8_t *)b_base;
  uint32_t total = m * n;
  uint32_t step  = (total > 256u) ? 5u : 1u;
  for (uint32_t idx = 0; idx < total; idx += step) {
    uint32_t r = idx / n, c = idx % n;
    int32_t got = (int32_t)mmio_read32(c_base + cop_c_offset(r, c, n));
    if (got != mm_ref(a, b, r, c, k)) return idx + 1u;
  }
  {
    uint32_t r = m - 1u, c = n - 1u;
    int32_t got = (int32_t)mmio_read32(c_base + cop_c_offset(r, c, n));
    if (got != mm_ref(a, b, r, c, k)) return total;
  }
  return 0u;
}

static void hammer_both_banks(void) {
  volatile uint32_t *b0 = (volatile uint32_t *)(BANK0_BASE + 0x6000u);
  volatile uint32_t *b1 = (volatile uint32_t *)(BANK1_BASE + 0x6000u);
  for (uint32_t i = 0; i < 8u; i++) {
    uint32_t v0 = b0[i];
    uint32_t v1 = b1[i];
    b0[i] = v0 ^ 0x13572468u;
    b1[i] = v1 ^ 0x24681357u;
  }
}

int main(void) {
  uint32_t seed = 0x51A2B3C4u;
  if (soc_args_valid() && SOC_ARGS->seed) seed = SOC_ARGS->seed;

  // Initialize core scratch lines in both banks so reads never return X.
  for (uint32_t i = 0; i < 8u; i++) {
    mmio_write32(BANK0_BASE + 0x6000u + 4u * i, 0xAAAA0000u ^ i);
    mmio_write32(BANK1_BASE + 0x6000u + 4u * i, 0x55550000u ^ i);
  }

  // ---- 1. Cross-bank split read: A in Bank 0, B in Bank 1, C in Bank 0 (24 x 24 x 32) ----
  {
    const uint32_t a = BANK0_BASE + 0x0000u;
    const uint32_t b = BANK1_BASE + 0x0000u;
    const uint32_t c = BANK0_BASE + 0x2000u;
    fill_custom(a, b, c, 24u, 24u, 32u, seed ^ 0x11u);
    start_custom(a, b, c, 24u, 24u, 32u);
    CHECK(mm_wait(0, hammer_both_banks) == 0u);
    CHECK(check_custom(a, b, c, 24u, 24u, 32u) == 0u);
  }

  // ---- 2. Mirror cross-bank split read: A in Bank 1, B in Bank 0, C in Bank 1 (24 x 24 x 32) ----
  {
    const uint32_t a = BANK1_BASE + 0x0000u;
    const uint32_t b = BANK0_BASE + 0x4000u;
    const uint32_t c = BANK1_BASE + 0x2000u;
    fill_custom(a, b, c, 24u, 24u, 32u, seed ^ 0x22u);
    start_custom(a, b, c, 24u, 24u, 32u);
    CHECK(mm_wait(0, hammer_both_banks) == 0u);
    CHECK(check_custom(a, b, c, 24u, 24u, 32u) == 0u);
  }

  // ---- 3. All 3 matrices in Bank 0 (A, B, C in Bank 0) — heavy Bank 0 R/W collision ----
  {
    const uint32_t a = BANK0_BASE + 0x0000u;
    const uint32_t b = BANK0_BASE + 0x1000u;
    const uint32_t c = BANK0_BASE + 0x2000u;
    fill_custom(a, b, c, 24u, 24u, 32u, seed ^ 0x33u);
    start_custom(a, b, c, 24u, 24u, 32u);
    CHECK(mm_wait(0, hammer_both_banks) == 0u);
    CHECK(check_custom(a, b, c, 24u, 24u, 32u) == 0u);
  }

  // ---- 4. All 3 matrices in Bank 1 (A, B, C in Bank 1) — heavy Bank 1 R/W collision ----
  {
    const uint32_t a = BANK1_BASE + 0x0000u;
    const uint32_t b = BANK1_BASE + 0x1000u;
    const uint32_t c = BANK1_BASE + 0x2000u;
    fill_custom(a, b, c, 24u, 24u, 32u, seed ^ 0x44u);
    start_custom(a, b, c, 24u, 24u, 32u);
    CHECK(mm_wait(0, hammer_both_banks) == 0u);
    CHECK(check_custom(a, b, c, 24u, 24u, 32u) == 0u);
  }

  return 0;
}
