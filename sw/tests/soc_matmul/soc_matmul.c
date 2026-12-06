// C = A * B on the coprocessor through the DMA, from boot to the result in L2 (SYS-02 with
// polling, SYS-03 with the interrupt; tests soc_matmul_poll and soc_matmul_irq of verif/uvm/top).
//
// SOC_ARGS (sw/common/soc.h) chooses the run; without it, 16 x 16 x 16 with data from seed 1,
// polling, checked by the core:
//   m, n, k    dimensions (multiples of 8, within the L2 buffers)
//   mode       SOC_MODE_IRQ, SOC_MODE_CHECK, SOC_MODE_FILL
//   seed       data of SOC_MODE_FILL, and the words of C a large check samples
//   arg[0]     jobs, one after the other on the same A and B (default 1); C is refilled with
//              MM_C_FILL before each, so every job has to write all of it
//   arg[1]     words of C the core checks at most (default 256; all of them if C is smaller)
// Leaves result[0] = cycles of the last job (mcycle before the start, after the end),
// result[1] = external interrupts taken. Returns 0 or an MM_ERR_* code (sw/common/matrix.h).
#include "matrix.h"

static void TRAP_HANDLER handler(void) {
  uint32_t cause = CSR_READ(mcause);
  if (cause != MCAUSE_IRQ_EXTERNAL) trap_fail(cause);
  mm_irq();
}

int main(void) {
  uint32_t m = 16, n = 16, k = 16, mode = SOC_MODE_CHECK | SOC_MODE_FILL, seed = 1;
  uint32_t jobs = 1, max_words = 256;
  if (soc_args_valid()) {
    m    = SOC_ARGS->m;
    n    = SOC_ARGS->n;
    k    = SOC_ARGS->k;
    mode = SOC_ARGS->mode;
    seed = SOC_ARGS->seed;
    if (SOC_ARGS->arg[0]) jobs = SOC_ARGS->arg[0];
    if (SOC_ARGS->arg[1]) max_words = SOC_ARGS->arg[1];
  }
  if (!mm_dims_ok(m, n, k)) return MM_ERR_ARGS;
  int irq = (mode & SOC_MODE_IRQ) != 0;

  if (mode & SOC_MODE_FILL) mm_fill(m, n, k, seed);
  if (irq) {
    trap_install(handler);
    irq_enable(MIE_MEIE);
  }

  for (uint32_t j = 0; j < jobs; j++) {
    mm_fill_c(m, n, MM_C_FILL);
    uint32_t t0 = read_mcycle();
    mm_start(m, n, k, irq);
    uint32_t err = mm_wait(irq, 0);
    SOC_ARGS->result[0] = read_mcycle() - t0;
    if (err) return err;
    if (irq && mm_irqs != j + 1u) return MM_ERR_IRQ;
    if (mode & SOC_MODE_CHECK) {
      err = mm_check(m, n, k, max_words, seed);
      if (err) return err;
    }
  }

  if (irq) irq_disable(MIE_MEIE);
  SOC_ARGS->result[1] = mm_irqs;
  return 0;
}
