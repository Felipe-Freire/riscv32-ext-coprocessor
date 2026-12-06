// Advanced DMA 3D addressing, 4 KiB burst splitting, per-channel IRQ_EN, BUSY write protection,
// partial WSTRB and SLVERR on soc_top (SYS-13, DMA-01..03, DMA-06; test soc_dma_3d_test):
//   1. Per-channel IRQ_EN on Ch0 and Ch1 (not only Ch2) + IRQ_EN=0 DONE on all channels.
//   2. 4 KiB boundary crossing on all three channels simultaneously (0x2000_0F80, 4F80, 8F80).
//   3. 3D transfers covering CNT1/CNT2 in {1, 2..4, >=5}, STRIDE1/STRIDE2 in {0, >0}, and LEN
//      across {small, med, large, xlarge}.
//   4. Writes to DMA configuration/CTRL registers while channel is BUSY are ignored (DMA-01).
//   5. Byte/halfword WSTRB accesses on DMA registers (including CTRL upper byte) and SLVERR on
//      invalid DMA offsets.
// (Zero-length/zero-count DMA starts are isolated in soc_dma_zero_len_test.)
// Returns 0 or the failing CHECK index (check.h).
#include "check.h"
#include "matrix.h"

static volatile uint32_t ext_irqs, last_fault, faults;

static void TRAP_HANDLER handler(void) {
  uint32_t cause = CSR_READ(mcause);
  if (cause == MCAUSE_IRQ_EXTERNAL) {
    ext_irqs++;
    for (uint32_t ch = 0; ch < 3u; ch++) {
      uint32_t st = dma_status(ch);
      if (st & (DMA_STATUS_DONE | DMA_STATUS_ERR)) dma_clear(ch);
    }
  } else if (!(cause & 0x80000000u)) {
    last_fault = cause;
    faults++;
    CSR_WRITE(mepc, CSR_READ(mepc) + 4u);
  } else {
    trap_fail(cause);
  }
}

static uint32_t wait_ch_done(uint32_t ch) {
  for (uint32_t i = 0; i < 500000u; i++) {
    uint32_t st = dma_status(ch);
    if (!(st & DMA_STATUS_BUSY)) return st;
  }
  return 0xFFFFFFFFu;
}

static void clear_all(void) {
  for (uint32_t ch = 0; ch < 3u; ch++) dma_clear(ch);
  for (uint32_t i = 0; i < 10000u && (mmio_read32(COP_STATUS) & COP_STATUS_BUSY); i++) {
  }
  (void)mmio_read32(COP_STATUS);
  mmio_write32(COP_STATUS, COP_STATUS_DONE);
}

int main(void) {
  trap_install(handler);

  // ---- 1. IRQ_EN=1 on Ch0 and Ch1 (not just Ch2) ----
  mm_fill(8u, 8u, 16u, 0x11223344u);
  mm_fill_c(8u, 8u, MM_C_FILL);
  irq_enable(MIE_MEIE);

  // Run with IRQ_EN on Ch0 only
  ext_irqs = 0;
  mmio_write32(COP_DIM_M, 8u);
  mmio_write32(COP_DIM_N, 8u);
  mmio_write32(COP_DIM_K, 16u);
  mmio_write32(COP_CTRL, COP_CTRL_START);
  dma_config(DMA_CH_C, L2_C_BUF, 256u, 1u, 0u, 1u, 0u);
  dma_config(DMA_CH_A, L2_A_BUF, 128u, 1u, 0u, 1u, 0u);
  dma_config(DMA_CH_B, L2_B_BUF, 128u, 1u, 0u, 1u, 0u);
  dma_start(DMA_CH_C, 0);
  dma_start(DMA_CH_A, 1);
  dma_start(DMA_CH_B, 0);
  CHECK(wait_ch_done(DMA_CH_C) != 0xFFFFFFFFu);
  CHECK(ext_irqs >= 1u);
  clear_all();
  CHECK(mm_check(8u, 8u, 16u, 64u, 0x11223344u) == 0u);

  // Run with IRQ_EN on Ch1 only
  ext_irqs = 0;
  mm_fill_c(8u, 8u, MM_C_FILL);
  mmio_write32(COP_CTRL, COP_CTRL_START);
  dma_start(DMA_CH_C, 0);
  dma_start(DMA_CH_A, 0);
  dma_start(DMA_CH_B, 1);
  CHECK(wait_ch_done(DMA_CH_C) != 0xFFFFFFFFu);
  CHECK(ext_irqs >= 1u);
  clear_all();
  CHECK(mm_check(8u, 8u, 16u, 64u, 0x11223344u) == 0u);
  irq_disable(MIE_MEIE);

  // ---- 3. 4 KiB boundary crossing on ALL 3 channels (16 x 16 x 32) ----
  // A at 0x2000_0F80 (LEN=256 crosses 0x2000_1000)
  // B at 0x2000_4F80 (LEN=512 crosses 0x2000_5000)
  // C at 0x2000_8F80 (LEN=1024 crosses 0x2000_9000)
  {
    const uint32_t a_base = 0x20000F80u;
    const uint32_t b_base = 0x20004F80u;
    const uint32_t c_base = 0x20008F80u;
    uint32_t st_rng = 0xCAFEBABEu;
    for (uint32_t off = 0; off < 16u * 32u; off += 4u) {
      uint32_t w = 0;
      for (int b = 0; b < 4; b++) w |= (uint32_t)mm_rand_elem(&st_rng) << (8 * b);
      mmio_write32(a_base + off, w);
      mmio_write32(L2_A_BUF + off, w);   // mirror at standard base for mm_check
    }
    for (uint32_t off = 0; off < 32u * 16u; off += 4u) {
      uint32_t w = 0;
      for (int b = 0; b < 4; b++) w |= (uint32_t)mm_rand_elem(&st_rng) << (8 * b);
      mmio_write32(b_base + off, w);
      mmio_write32(L2_B_BUF + off, w);
    }
    for (uint32_t off = 0; off < 1024u; off += 4u) mmio_write32(c_base + off, MM_C_FILL);

    mmio_write32(COP_DIM_M, 16u);
    mmio_write32(COP_DIM_N, 16u);
    mmio_write32(COP_DIM_K, 32u);
    mmio_write32(COP_CTRL, COP_CTRL_START);
    dma_config(DMA_CH_C, c_base, 1024u, 1u, 0u, 1u, 0u);
    dma_config(DMA_CH_A, a_base, 256u,  2u, 0u, 2u, 256u);
    dma_config(DMA_CH_B, b_base, 512u,  2u, 0u, 1u, 0u);
    dma_start(DMA_CH_C, 0);
    dma_start(DMA_CH_A, 0);
    dma_start(DMA_CH_B, 0);
    CHECK(wait_ch_done(DMA_CH_C) == DMA_STATUS_DONE);
    CHECK(wait_ch_done(DMA_CH_A) == DMA_STATUS_DONE);
    CHECK(wait_ch_done(DMA_CH_B) == DMA_STATUS_DONE);
    clear_all();

    // Copy C to L2_C_BUF and validate every word against reference.
    for (uint32_t off = 0; off < 1024u; off += 4u) {
      mmio_write32(L2_C_BUF + off, mmio_read32(c_base + off));
    }
    CHECK(mm_check(16u, 16u, 32u, 256u, 1u) == 0u);
  }

  // ---- 4. Full 3D addressing: CNT1>=5, CNT2>=5, STRIDE1>0, STRIDE2>0, LEN small..xlarge ----
  // 40 x 40 x 8 (5x5 tiles):
  //   Ch0: LEN=64 (small), CNT1=5 (large), STRIDE1=0, CNT2=5 (large), STRIDE2=64 (nonzero)
  //   Ch1: LEN=320 (large), CNT1=5 (large), STRIDE1=0, CNT2=1, STRIDE2=0
  //   Ch2: 5 planes of 5 tiles of 256 B with padded STRIDE1=272 (nonzero) and STRIDE2=1536 (nonzero)
  {
    mm_fill(40u, 40u, 8u, 0xA1B2C3D4u);
    const uint32_t c_stride1 = 272u;
    const uint32_t c_stride2 = 1536u;
    for (uint32_t p = 0; p < 5u; p++) {
      for (uint32_t r = 0; r < 5u; r++) {
        uint32_t base = L2_C_BUF + p * c_stride2 + r * c_stride1;
        for (uint32_t off = 0; off < 256u; off += 4u) mmio_write32(base + off, MM_C_FILL);
      }
    }
    mmio_write32(COP_DIM_M, 40u);
    mmio_write32(COP_DIM_N, 40u);
    mmio_write32(COP_DIM_K, 8u);
    mmio_write32(COP_CTRL, COP_CTRL_START);
    dma_config(DMA_CH_C, L2_C_BUF, 256u, 5u, c_stride1, 5u, c_stride2);
    dma_config(DMA_CH_A, L2_A_BUF, 64u,  5u, 0u,        5u, 64u);
    dma_config(DMA_CH_B, L2_B_BUF, 320u, 5u, 0u,        1u, 0u);
    dma_start(DMA_CH_C, 0);
    dma_start(DMA_CH_A, 0);
    dma_start(DMA_CH_B, 0);
    CHECK(wait_ch_done(DMA_CH_C) == DMA_STATUS_DONE);
    CHECK(wait_ch_done(DMA_CH_A) == DMA_STATUS_DONE);
    CHECK(wait_ch_done(DMA_CH_B) == DMA_STATUS_DONE);
    clear_all();

    // Spot-check first tile (0,0) and last tile (4,4) at padded 3D addresses.
    mm_qs_init();
    const int8_t *a_ptr = (const int8_t *)L2_A_BUF;
    const int8_t *b_ptr = (const int8_t *)L2_B_BUF;
    for (uint32_t ti = 0; ti < 5u; ti += 4u) {
      for (uint32_t tj = 0; tj < 5u; tj += 4u) {
        uint32_t tile_base = L2_C_BUF + ti * c_stride2 + tj * c_stride1;
        for (uint32_t r = 0; r < 8u; r++) {
          for (uint32_t c = 0; c < 8u; c++) {
            int32_t got = (int32_t)mmio_read32(tile_base + 4u * (8u * r + c));
            CHECK(got == mm_ref(a_ptr, b_ptr, 8u * ti + r, 8u * tj + c, 8u));
          }
        }
      }
    }
  }

  // Also test STRIDE1 > 0 on read channels (Ch0 and Ch1): 8 x 8 x 8 read as 4 rows of 16 B with
  // STRIDE1 = 32 B (padded source buffers), C written contiguously with xlarge LEN via next test.
  {
    const uint32_t a_pad = 0x20002000u;
    const uint32_t b_pad = 0x20006000u;
    mm_fill(8u, 8u, 8u, 0x55AA33CCu);
    for (uint32_t r = 0; r < 4u; r++) {
      for (uint32_t w = 0; w < 4u; w++) {
        mmio_write32(a_pad + r * 32u + w * 4u, mmio_read32(L2_A_BUF + r * 16u + w * 4u));
        mmio_write32(b_pad + r * 32u + w * 4u, mmio_read32(L2_B_BUF + r * 16u + w * 4u));
      }
    }
    mm_fill_c(8u, 8u, MM_C_FILL);
    mmio_write32(COP_DIM_M, 8u);
    mmio_write32(COP_DIM_N, 8u);
    mmio_write32(COP_DIM_K, 8u);
    mmio_write32(COP_CTRL, COP_CTRL_START);
    dma_config(DMA_CH_C, L2_C_BUF, 256u, 1u, 0u,  1u, 0u);
    dma_config(DMA_CH_A, a_pad,    16u,  4u, 32u, 1u, 0u);
    dma_config(DMA_CH_B, b_pad,    16u,  4u, 32u, 1u, 0u);
    dma_start(DMA_CH_C, 0);
    dma_start(DMA_CH_A, 0);
    dma_start(DMA_CH_B, 0);
    CHECK(wait_ch_done(DMA_CH_C) == DMA_STATUS_DONE);
    clear_all();
    CHECK(mm_check(8u, 8u, 8u, 64u, 0x55AA33CCu) == 0u);
  }

  // ---- 5. BUSY write protection (DMA-01) + xlarge LEN (2304 B for 24x24) ----
  {
    mm_fill(24u, 24u, 32u, 0x778899AAu);
    mm_fill_c(24u, 24u, MM_C_FILL);
    mm_start(24u, 24u, 32u, 0);
    // While Ch2 is BUSY, attempt to corrupt all its configuration and CTRL registers.
    uint32_t busy_writes = 0;
    if (dma_status(DMA_CH_C) & DMA_STATUS_BUSY) {
      mmio_write32(DMA_ADDR(DMA_CH_C),    0x12345670u);
      mmio_write32(DMA_LEN(DMA_CH_C),     0x00000010u);
      mmio_write32(DMA_CNT1(DMA_CH_C),    99u);
      mmio_write32(DMA_STRIDE1(DMA_CH_C), 0x100u);
      mmio_write32(DMA_CNT2(DMA_CH_C),    88u);
      mmio_write32(DMA_STRIDE2(DMA_CH_C), 0x200u);
      mmio_write32(DMA_CTRL(DMA_CH_C),    DMA_CTRL_START | DMA_CTRL_IRQ_EN);
      busy_writes = 1;
    }
    CHECK(busy_writes == 1u);
    CHECK(mm_wait(0, 0) == 0u);
    // Original configuration registers must be intact (checked both here and by RAL).
    CHECK(mmio_read32(DMA_ADDR(DMA_CH_C))    == L2_C_BUF);
    CHECK(mmio_read32(DMA_LEN(DMA_CH_C))     == 4u * 24u * 24u);
    CHECK(mmio_read32(DMA_CNT1(DMA_CH_C))    == 1u);
    CHECK(mmio_read32(DMA_STRIDE1(DMA_CH_C)) == 0u);
    CHECK(mmio_read32(DMA_CNT2(DMA_CH_C))    == 1u);
    CHECK(mmio_read32(DMA_STRIDE2(DMA_CH_C)) == 0u);
    CHECK(mmio_read32(DMA_CTRL(DMA_CH_C))    == 0u);   // IRQ_EN remained 0, START reads 0
    CHECK(mm_check(24u, 24u, 32u, 256u, 0x778899AAu) == 0u);
  }

  // ---- 6. Byte/halfword WSTRB on DMA regs + SLVERR on unmapped DMA offsets ----
  mmio_write32(DMA_ADDR(DMA_CH_A), 0x01234567u);
  *(volatile uint8_t *)(DMA_ADDR(DMA_CH_A) + 1u)  = 0xABu;
  *(volatile uint16_t *)(DMA_ADDR(DMA_CH_A) + 2u) = 0xCDEFu;
  CHECK(mmio_read32(DMA_ADDR(DMA_CH_A)) == 0xCDEFAB67u);
  CHECK(*(volatile uint8_t *)(DMA_ADDR(DMA_CH_A) + 1u) == 0xABu);
  CHECK(*(volatile uint16_t *)(DMA_ADDR(DMA_CH_A) + 2u) == 0xCDEFu);
  // Byte write to upper byte of CTRL (WSTRB[0]=0): must not modify IRQ_EN or start the channel.
  *(volatile uint8_t *)(DMA_CTRL(DMA_CH_A) + 1u) = 0xFFu;
  CHECK(mmio_read32(DMA_CTRL(DMA_CH_A)) == 0u);
  CHECK(dma_status(DMA_CH_A) == 0u);

  faults = 0;
  (void)mmio_read32(DMA_BASE + 0x60u);
  CHECK(faults == 1u && last_fault == MCAUSE_LOAD_FAULT);
  mmio_write32(DMA_BASE + 0x60u, 0xDEADBEEFu);
  CHECK(faults == 2u && last_fault == MCAUSE_STORE_FAULT);
  (void)mmio_read32(DMA_BASE + 0xFFCu);
  CHECK(faults == 3u && last_fault == MCAUSE_LOAD_FAULT);
  mmio_write32(DMA_BASE + 0xFFCu, 0u);
  CHECK(faults == 4u && last_fault == MCAUSE_STORE_FAULT);
  CHECK(mmio_read32(DMA_ADDR(DMA_CH_A)) == 0xCDEFAB67u);

  return 0;
}
