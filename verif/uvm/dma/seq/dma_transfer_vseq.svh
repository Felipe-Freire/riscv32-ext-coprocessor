// Zero-length / zero-count sequence (DMA-08) and 3D addressing / 4 KiB splitting sequence (DMA-02).

class dma_zero_len_vseq extends dma_base_vseq;

  `uvm_object_utils(dma_zero_len_vseq)

  function new(string name = "dma_zero_len_vseq");
    super.new(name);
  endfunction

  task body();
    bit [31:0] st;
    int unsigned rd_before, wr_before;

    set_fast_bus();
    p_sequencer.cfg.axil_cfg.delays = 1'b0;

    for (int c = 0; c < 3; c++) begin
      // Three zero cases x IRQ_EN={0,1}: LEN=0, CNT1=0, CNT2=0
      for (int mode = 0; mode < 3; mode++) begin
        bit [31:0] len  = (mode == 0) ? 32'd0 : 32'd64;
        bit [31:0] cnt1 = (mode == 1) ? 32'd0 : 32'd2;
        bit [31:0] cnt2 = (mode == 2) ? 32'd0 : 32'd2;
        for (int irq = 0; irq < 2; irq++) begin
          rd_before = p_sequencer.axi_slv.n_rd_bursts;
          wr_before = p_sequencer.axi_slv.n_wr_bursts;

          cfg_ch(c, 32'h2000_0000, len, cnt1, 64, cnt2, 128);
          start_ch(c, bit'(irq));
          p_sequencer.cfg.tb_vif.wait_cycles(2);

          reg_rd_ok(ch_addr(c, 5'h1C), st);
          if (st !== 32'h0000_0002) begin
            `uvm_error("DMA_ZERO", $sformatf(
              "ch%0d mode=%0d (len=%0d cnt1=%0d cnt2=%0d irq=%0d): expected STATUS=0x2 (DONE,!BUSY,!ERR), got 0x%08h",
              c, mode, len, cnt1, cnt2, irq, st))
          end
          if (p_sequencer.cfg.tb_vif.cb.irq_o !== bit'(irq)) begin
            `uvm_error("DMA_ZERO", $sformatf(
              "ch%0d mode=%0d irq_o=%b, expected %b",
              c, mode, p_sequencer.cfg.tb_vif.cb.irq_o, bit'(irq)))
          end
          if (p_sequencer.axi_slv.n_rd_bursts != rd_before ||
              p_sequencer.axi_slv.n_wr_bursts != wr_before) begin
            `uvm_error("DMA_ZERO", $sformatf(
              "ch%0d mode=%0d issued AXI4 traffic on zero-length start!", c, mode))
          end

          clear_ch(c, 2'b11);
          reg_rd_ok(ch_addr(c, 5'h1C), st);
          if (st !== 32'h0) begin
            `uvm_error("DMA_ZERO", $sformatf(
              "ch%0d mode=%0d STATUS not 0 after W1C clear (got 0x%08h)", c, mode, st))
          end
        end
      end

      // Also exercise all-zero (LEN=0, CNT1=0, CNT2=0)
      cfg_ch(c, 32'h2000_0000, 0, 0, 0, 0, 0);
      start_ch(c, 1'b0);
      reg_rd_ok(ch_addr(c, 5'h1C), st);
      if (st !== 32'h0000_0002) begin
        `uvm_error("DMA_ZERO", $sformatf("ch%0d all-zero START got STATUS=0x%08h", c, st))
      end
      clear_ch(c, 2'b11);

      // Verify channel is NOT stuck BUSY by executing a real 16-byte transfer right after.
      // Guard with BUSY check so a hung channel does not hang C-stream driving forever.
      reg_rd_ok(ch_addr(c, 5'h1C), st);
      if (!st[0]) begin
        run_single_job(c, 32'h2000_0100 + c * 32'h100, 32, 1, 0, 1, 0, 1'b1, 32'h7E00 + c);
      end else begin
        `uvm_error("DMA_ZERO", $sformatf(
          "ch%0d skipping follow-up transfer because BUSY is stuck high (STATUS=0x%08h)", c, st))
      end
    end
  endtask

endclass

class dma_addr_4k_vseq extends dma_base_vseq;

  `uvm_object_utils(dma_addr_4k_vseq)

  function new(string name = "dma_addr_4k_vseq");
    super.new(name);
  endfunction

  task body();
    set_fast_bus();

    for (int c = 0; c < 3; c++) begin
      bit [31:0] base = 32'h2000_0000 + c * 32'h4000;

      // Single-beat (ARLEN/AWLEN=0), short (1..7), mid (8..14), max (15)
      run_single_job(c, base, 16,  1, 0, 1, 0, 1'b0, 32'hA001 + c);
      run_single_job(c, base, 64,  1, 0, 1, 0, 1'b1, 32'hA002 + c);
      run_single_job(c, base, 192, 1, 0, 1, 0, 1'b0, 32'hA003 + c);
      run_single_job(c, base, 256, 1, 0, 1, 0, 1'b1, 32'hA004 + c);

      // Large (>256B -> multi-burst) and xlarge (>1024B)
      run_single_job(c, base, 544,  1, 0, 1, 0, 1'b0, 32'hA005 + c);
      run_single_job(c, base, 1280, 1, 0, 1, 0, 1'b1, 32'hA006 + c);

      // Odd 8-byte aligned row lengths on read channels (Ch0, Ch1)
      if (c < 2) begin
        run_single_job(c, base, 8,   3, 16, 2, 64,  1'b0, 32'hA007 + c);
        run_single_job(c, base, 24,  2, 32, 2, 128, 1'b1, 32'hA008 + c);
      end

      // 2D stride1 relations: zero (repeat), ==len (contiguous), >len (gap), 0<s1<len (overlap)
      run_single_job(c, base, 64, 3, 0,   1, 0, 1'b0, 32'hA010 + c);
      run_single_job(c, base, 64, 4, 64,  1, 0, 1'b0, 32'hA011 + c);
      run_single_job(c, base, 64, 5, 128, 1, 0, 1'b1, 32'hA012 + c);
      run_single_job(c, base, 64, 3, 32,  1, 0, 1'b0, 32'hA013 + c);

      // 3D cnt2 in {small 2..4, large >=5} with stride2 == 0 and stride2 > 0
      run_single_job(c, base, 32, 2, 48, 3, 0,   1'b0, 32'hA020 + c);
      run_single_job(c, base, 32, 2, 48, 5, 160, 1'b1, 32'hA021 + c);

      // Unaligned low address bits [3:0] -> masked to 16-byte alignment by dma_addr_gen
      run_single_job(c, base | 32'h0000_000D, 48, 2, 64, 1, 0, 1'b0, 32'hA030 + c);

      // Exact 4 KiB boundary splits: rem_to_4k == 1 (0xFF0), few 2..7 (0xFC0 -> 4), upper 8..15 (0xF40 -> 12)
      run_single_job(c, base + 32'h0FF0, 256, 1, 0, 1, 0, 1'b0, 32'hA040 + c);
      run_single_job(c, base + 32'h0FC0, 256, 2, 320, 1, 0, 1'b1, 32'hA041 + c);
      run_single_job(c, base + 32'h0F40, 512, 1, 0, 1, 0, 1'b0, 32'hA042 + c);

      // Exact landing on 4 KiB boundary without split (0xF00 + 256B = 0x1000 -> rem_to_4k == 16)
      run_single_job(c, base + 32'h0F00, 256, 1, 0, 1, 0, 1'b0, 32'hA043 + c);
      // Crossing 4 KiB boundary via multi-row 3D stride
      run_single_job(c, base + 32'h1FB0, 128, 3, 128, 2, 512, 1'b1, 32'hA044 + c);
    end

    // High-bit address / stride accumulator toggle sweep (disable range check briefly)
    p_sequencer.cfg.axi_cfg.check_range = 1'b0;
    for (int c = 0; c < 3; c++) begin
      run_single_job(c, 32'hA5A5_5A50, 32, 2, 32'h1234_5670, 2, 32'h0F0F_F0F0,
                     1'b0, 32'hAF00 + c, 0, 0, 1'b0);
      run_single_job(c, 32'h5A5A_A5A0, 32, 2, 32'h8000_0010, 2, 32'h4000_0020,
                     1'b0, 32'hAF10 + c, 0, 0, 1'b0);
    end
    p_sequencer.cfg.axi_cfg.check_range = 1'b1;
  endtask

endclass
