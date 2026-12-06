// Exact SoC matrix-tiling descriptor patterns from sw/common/coproc.h (DMA-02, DMA-05):
//   - single tile:  8 x 8 x 16
//   - row of tiles: 8 x 24 x 16
//   - col of tiles: 24 x 8 x 16
//   - grid:         16 x 24 x 16, 24 x 24 x 32
//   - odd K:        8 x 8 x 1, 8 x 16 x 3, 16 x 8 x 5 (padded 16B panel stride when ti > 1)
class dma_matmul_vseq extends dma_base_vseq;

  `uvm_object_utils(dma_matmul_vseq)

  function new(string name = "dma_matmul_vseq");
    super.new(name);
  endfunction

  task automatic run_matmul(int unsigned m, int unsigned n, int unsigned k,
                            int unsigned shape_bin, bit [31:0] tag,
                            bit [31:0] a_base = 32'h2000_0000,
                            bit [31:0] b_base = 32'h2000_4000,
                            bit [31:0] c_base = 32'h2000_8000);
    int unsigned ti     = m / 8;
    int unsigned tj     = n / 8;
    int unsigned a_len  = 8 * k;
    int unsigned a_s2   = (ti > 1) ? ((a_len + 15) & ~15) : 0;
    int unsigned b_len  = k * n;
    int unsigned c_len  = 4 * m * n;
    int unsigned c_cnt  = c_len / 16;
    bit [31:0]   st0, st1, st2;
    bit [AXIS_MAX_DW-1:0] c_beats[$];

    fill_l2_for_job(a_base, a_len, tj, 0, ti, a_s2, tag ^ 32'hAA00_0000);
    fill_l2_for_job(b_base, b_len, ti, 0, 1,  0,    tag ^ 32'hBB00_0000);
    gen_c_beats(c_cnt, tag ^ 32'hCC00_0000, c_beats);

    // Match sw/common/coproc.h programming order: Ch2 (C), Ch0 (A), Ch1 (B)
    cfg_ch(2, c_base, c_len, 1,  0, 1,  0);
    cfg_ch(0, a_base, a_len, tj, 0, ti, a_s2);
    cfg_ch(1, b_base, b_len, ti, 0, 1,  0);

    start_ch(2, 1'b1);
    start_ch(0, 1'b0);
    start_ch(1, 1'b0);

    fork
      send_c_beats(c_beats, 15, 4);
      begin
        wait_ch_end(0, st0);
        wait_ch_end(1, st1);
        wait_ch_end(2, st2);
      end
    join

    if (st0 !== 32'h2 || st1 !== 32'h2 || st2 !== 32'h2) begin
      `uvm_error("DMA_MM", $sformatf("matmul %0dx%0dx%0d status=[0x%0h,0x%0h,0x%0h]",
                                     m, n, k, st0, st1, st2))
    end
    verify_l2_written(c_base, c_len, 1, 0, 1, 0, c_beats);
    if (p_sequencer.cov != null) p_sequencer.cov.sample_matmul_shape(shape_bin);
    clear_ch(0, 2'b11);
    clear_ch(1, 2'b11);
    clear_ch(2, 2'b11);
  endtask

  task body();
    set_fast_bus();
    p_sequencer.cfg.axi_cfg.r_interleave = 1'b1;
    p_sequencer.cfg.axi_cfg.ar_ready_pct = 75;
    p_sequencer.cfg.axi_cfg.r_valid_pct  = 85;
    p_sequencer.cfg.a_cfg.ready_pct      = 80;
    p_sequencer.cfg.b_cfg.ready_pct      = 80;

    run_matmul(8,  8,  16, 0, 32'h0100); // single tile
    run_matmul(8,  24, 16, 1, 32'h0200); // row of tiles
    run_matmul(24, 8,  16, 2, 32'h0300); // col of tiles
    run_matmul(16, 24, 16, 3, 32'h0400, 32'h2000_0F80, 32'h2000_4FC0, 32'h2000_8F40); // grid across 4 KiB
    run_matmul(24, 24, 32, 3, 32'h0500); // larger grid
    run_matmul(8,  8,  1,  4, 32'h0600); // odd K=1
    run_matmul(8,  16, 3,  4, 32'h0700); // odd K=3
    run_matmul(16, 8,  5,  4, 32'h0800); // odd K=5, 2 tile rows
  endtask

endclass
