// The core on the L2 while a job runs (SYS-05, BUS-04; test soc_concurrent of verif/uvm/top).
//
// A job of M x N x K starts; until it ends, the core writes and reads back words in the free part
// of both banks (past A and B in bank 0, past C in bank 1, where the DMA writes) and reads A and B,
// which the DMA is reading, checking their checksum. Then C is checked: the traffic of the core
// must not change it, and nothing may hang.
//
// SOC_ARGS: m, n, k (default 32 x 32 x 64), mode (SOC_MODE_IRQ, SOC_MODE_CHECK; FILL always),
// seed. result[0] = cycles of the job, result[1] = accesses of the core while it ran.
#include "matrix.h"

#define CC_ERR_SCRATCH  0x30u   // a word the core wrote read back different
#define CC_ERR_AB       0x31u   // A or B changed
#define CC_ERR_OVERLAP  0x32u   // no access of the core while the job ran

static uint32_t cc_scratch0, cc_scratch1, cc_words0, cc_words1;
static uint32_t cc_ab_sum, cc_a_words, cc_ab_words, cc_state, cc_accesses, cc_err, cc_pos;

static void TRAP_HANDLER handler(void) {
  uint32_t cause = CSR_READ(mcause);
  if (cause != MCAUSE_IRQ_EXTERNAL) trap_fail(cause);
  mm_irq();
}

static uint32_t ab_word(uint32_t i) {
  return i < cc_a_words ? mmio_read32(L2_A_BUF + 4u * i)
                        : mmio_read32(L2_B_BUF + 4u * (i - cc_a_words));
}

// One round of traffic: a word written and read back in each bank, and one word of A or B.
static void traffic(void) {
  uint32_t v  = mm_rand(&cc_state);
  uint32_t a0 = cc_scratch0 + 4u * (v % cc_words0);
  uint32_t a1 = cc_scratch1 + 4u * ((v >> 16) % cc_words1);
  mmio_write32(a0, v);
  mmio_write32(a1, ~v);
  if (mmio_read32(a0) != v || mmio_read32(a1) != ~v) cc_err = CC_ERR_SCRATCH;
  (void)ab_word(cc_pos);
  cc_pos = (cc_pos + 1u) % cc_ab_words;
  cc_accesses += 5u;
}

static uint32_t ab_checksum(void) {
  uint32_t sum = 0;
  for (uint32_t i = 0; i < cc_ab_words; i++) sum = (sum << 1 | sum >> 31) ^ ab_word(i);
  return sum;
}

int main(void) {
  uint32_t m = 32, n = 32, k = 64, mode = SOC_MODE_CHECK, seed = 1;
  if (soc_args_valid()) {
    m    = SOC_ARGS->m;
    n    = SOC_ARGS->n;
    k    = SOC_ARGS->k;
    mode = SOC_ARGS->mode;
    seed = SOC_ARGS->seed;
  }
  if (!mm_dims_ok(m, n, k)) return MM_ERR_ARGS;
  int irq = (mode & SOC_MODE_IRQ) != 0;

  // Free space: bank 0 past B (A and B take m*k bytes each from their buffers' start), bank 1 past C.
  cc_scratch0 = L2_B_BUF + ((k * n + 15u) & ~15u);
  cc_words0   = (L2_B_BUF + L2_B_BUF_SIZE - cc_scratch0) / 4u;
  cc_scratch1 = L2_C_BUF + 4u * m * n;
  cc_words1   = (L2_C_BUF + L2_C_BUF_SIZE - cc_scratch1) / 4u;
  if (cc_words0 == 0 || cc_words1 == 0) return MM_ERR_ARGS;
  cc_a_words  = m * k / 4u;
  cc_ab_words = cc_a_words + k * n / 4u;
  cc_state    = seed ^ 0x5A5A5A5Au;

  mm_fill(m, n, k, seed);
  mm_fill_c(m, n, MM_C_FILL);
  cc_ab_sum = ab_checksum();
  if (irq) {
    trap_install(handler);
    irq_enable(MIE_MEIE);
  }

  uint32_t t0 = read_mcycle();
  mm_start(m, n, k, irq);
  uint32_t err = mm_wait(irq, traffic);
  SOC_ARGS->result[0] = read_mcycle() - t0;
  SOC_ARGS->result[1] = cc_accesses;
  if (irq) irq_disable(MIE_MEIE);
  if (err) return err;
  if (cc_err) return cc_err;
  if (cc_accesses == 0) return CC_ERR_OVERLAP;
  if (ab_checksum() != cc_ab_sum) return CC_ERR_AB;
  return (mode & SOC_MODE_CHECK) ? mm_check(m, n, k, 256u, seed) : 0;
}
