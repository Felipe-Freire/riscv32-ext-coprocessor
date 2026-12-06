// Stream data-path stress sequence (DMA-03, DMA-04, DMA-10):
//   - 128->64 unpacking low-half-first and odd 8-byte rows (LEN = 8, 24, 40, 264) on Ch0 & Ch1
//   - Heavy A/B TREADY backpressure filling read FIFOs to full (16), partial, empty and push+pop
//   - Heavy C TVALID gaps and slow AXI4 write slave filling Ch2 FIFO to full (16), stalling C
//     stream (none, short 1..3, long >=4), and simultaneous push+pop
//   - Excess C-stream beat bounding: offers an extra early C beat while Ch2 is in WrWaitB,
//     then starts a follow-up Ch2 transfer that must consume that exact beat first (not lose it
//     or pull stale FIFO data).
class dma_streams_vseq extends dma_base_vseq;

  `uvm_object_utils(dma_streams_vseq)

  function new(string name = "dma_streams_vseq");
    super.new(name);
  endfunction

  task body();
    bit [31:0] st;

    set_fast_bus();

    // 1. Odd 8-byte row unpacking on Ch0 and Ch1 (including >256B multi-burst odd row)
    for (int c = 0; c < 2; c++) begin
      int unsigned odd_lens[4] = '{8, 24, 40, 264};
      foreach (odd_lens[i]) begin
        run_single_job(c, 32'h2000_0000 + c * 32'h1000, odd_lens[i], 3,
                       ((odd_lens[i] + 15) & ~15), 2, 512, 1'b0, 32'h5000 + c * 16 + i);
      end
    end

    // 2. Drive Ch0 and Ch1 read FIFOs to FULL (16 entries), then drain with push+pop overlap
    for (int c = 0; c < 2; c++) begin
      axis_agent_cfg scfg = (c == 0) ? p_sequencer.cfg.a_cfg : p_sequencer.cfg.b_cfg;
      fill_l2_range(32'h2000_2000 + c * 32'h1000, 48, 32'h5100 + c);
      scfg.ready_pct = 0;
      scfg.stall_pct = 0;
      cfg_ch(c, 32'h2000_2000 + c * 32'h1000, 768, 1, 0, 1, 0); // 48 x 16B = 3 full 16-beat bursts
      start_ch(c, 1'b0);

      // Hold TREADY low long enough for burst 0 (16 beats) to completely fill the 16-entry FIFO
      if (!p_sequencer.cfg.gls) begin
        int unsigned guard = 0;
        while (guard < 200) begin
          logic [4:0] cnt = (c == 0) ? p_sequencer.cfg.tb_vif.cb.rd_a_fifo_cnt
                                     : p_sequencer.cfg.tb_vif.cb.rd_b_fifo_cnt;
          if (cnt == dma_pkg::FIFO_DEPTH[4:0]) break;
          p_sequencer.cfg.tb_vif.wait_cycles(1);
          guard++;
        end
        p_sequencer.cfg.tb_vif.wait_cycles(6); // force long >=4 stall bin & full r_ready=0
      end else begin
        p_sequencer.cfg.tb_vif.wait_cycles(40);
      end

      // Re-enable with full rate first (guarantees simultaneous push+pop on remaining bursts)
      scfg.ready_pct = 100;
      p_sequencer.cfg.tb_vif.wait_cycles(12);
      // Then moderate randomized stalls (hits none, short 1..3, long >=4)
      scfg.ready_pct = 45;
      scfg.stall_pct = 20;
      scfg.max_stall = 8;
      wait_ch_end(c, st);
      clear_ch(c, 2'b11);
      scfg.ready_pct = 100;
      scfg.stall_pct = 0;
    end

    // 3. Drive Ch2 write FIFO to FULL (16 entries), stall C stream (short & long), plus push+pop
    begin
      bit [AXIS_MAX_DW-1:0] c_beats[$];
      gen_c_beats(48, 32'h5200, c_beats);
      // Hold AWREADY/WREADY low initially so incoming C beats pack Ch2 FIFO completely full
      p_sequencer.cfg.axi_cfg.aw_ready_pct = 0;
      p_sequencer.cfg.axi_cfg.w_ready_pct  = 0;
      cfg_ch(2, 32'h2000_4000, 768, 1, 0, 1, 0);
      start_ch(2, 1'b0);

      fork
        send_c_beats(c_beats, 0, 0);
        begin
          if (!p_sequencer.cfg.gls) begin
            int unsigned guard = 0;
            while (guard < 200 && p_sequencer.cfg.tb_vif.cb.wr_c_fifo_cnt != dma_pkg::FIFO_DEPTH[4:0]) begin
              p_sequencer.cfg.tb_vif.wait_cycles(1);
              guard++;
            end
            p_sequencer.cfg.tb_vif.wait_cycles(8); // hold full -> C beat experiences long stall (>=4)
          end else begin
            p_sequencer.cfg.tb_vif.wait_cycles(35);
          end
          // Release write channel at 100% -> hits simultaneous push+pop during WrSendW
          p_sequencer.cfg.axi_cfg.aw_ready_pct = 100;
          p_sequencer.cfg.axi_cfg.w_ready_pct  = 100;
          p_sequencer.cfg.tb_vif.wait_cycles(10);
          // Add mild WREADY stalls to cover short (1..3) C stalls
          p_sequencer.cfg.axi_cfg.w_ready_pct  = 50;
          wait_ch_end(2, st);
        end
      join
      verify_l2_written(32'h2000_4000, 768, 1, 0, 1, 0, c_beats);
      clear_ch(2, 2'b11);
    end

    // 4. Sparse C TVALID gaps (none, short 1..3, long >=4) exercising WrWaitDat pauses
    set_fast_bus();
    run_single_job(2, 32'h2000_5000, 256, 2, 256, 1, 0, 1'b0, 32'h5300, 55, 8);

    // 5. Back-to-back C stream bounding (DMA-10): stream sends 2 beats for job 1 PLUS 2 beats
    //    intended for job 2 continuously while job 1 waits in WrWaitB (slow B response).
    //    Ch2 MUST deassert c_tready_o after accepting job 1's 2 beats and MUST NOT swallow job 2's
    //    beats into its FIFO during WrWaitB!
    begin
      bit [AXIS_MAX_DW-1:0] all_beats[$], j1_beats[$], j2_beats[$];
      bit [31:0] st1, st2;
      gen_c_beats(2, 32'h5401, j1_beats);
      gen_c_beats(2, 32'h5402, j2_beats);
      all_beats = {j1_beats, j2_beats};

      set_fast_bus();
      p_sequencer.cfg.axi_cfg.b_delay_min = 12;
      p_sequencer.cfg.axi_cfg.b_delay_max = 12;
      p_sequencer.cfg.axil_cfg.delays     = 1'b0;

      cfg_ch(2, 32'h2000_6000, 32, 1, 0, 1, 0);
      start_ch(2, 1'b0);

      fork
        send_c_beats(all_beats, 0, 0);
        begin
          wait_ch_end(2, st1);
          clear_ch(2, 2'b11);
          // Start job 2 right away: it must capture j2_beats cleanly without stale data or timeout
          p_sequencer.cfg.axi_cfg.b_delay_min = 0;
          p_sequencer.cfg.axi_cfg.b_delay_max = 0;
          cfg_ch(2, 32'h2000_6100, 32, 1, 0, 1, 0);
          start_ch(2, 1'b0);
          wait_ch_end(2, st2, 2000);
          clear_ch(2, 2'b11);
        end
      join
      verify_l2_written(32'h2000_6000, 32, 1, 0, 1, 0, j1_beats);
      verify_l2_written(32'h2000_6100, 32, 1, 0, 1, 0, j2_beats);
    end
  endtask

endclass
