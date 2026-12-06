// Constrained-random 3-channel concurrent stress sequence (+JOBS=<n>).
// Mixes single, dual-read, read+write and all-3-channel runs with randomized 3D geometries,
// 4 KiB boundary crossings, odd 8-byte read rows, randomized AXI4/AXI4-Lite/stream stalls,
// R-beat interleaving, occasional writes while BUSY, and occasional error injection + recovery.
class dma_rand_vseq extends dma_base_vseq;

  int unsigned num_jobs   = 25;
  bit          allow_zero = 1'b0; // enabled by nightly/post-fix or +RAND_ZERO=1
  bit          allow_err  = 1'b1;

  `uvm_object_utils(dma_rand_vseq)

  function new(string name = "dma_rand_vseq");
    super.new(name);
  endfunction

  task body();
    for (int unsigned iter = 0; iter < num_jobs; iter++) begin
      bit [2:0]             mask;
      dma_job               jobs[3];
      bit [AXIS_MAX_DW-1:0] c_beats[$];
      bit [2:0]             inj_err = 3'b000;
      bit [31:0]            st;
      int unsigned          c_gap_pct = $urandom_range(40, 0);
      int unsigned          c_max_gap = $urandom_range(6, 1);

      // Randomize bus & stream stall profiles per iteration
      p_sequencer.cfg.axil_cfg.delays      = ($urandom_range(99) < 70);
      p_sequencer.cfg.axi_cfg.ar_ready_pct = $urandom_range(100, 35);
      p_sequencer.cfg.axi_cfg.ar_stall_pct = ($urandom_range(99) < 40) ? $urandom_range(35, 5) : 0;
      p_sequencer.cfg.axi_cfg.ar_stall_max = $urandom_range(6, 2);
      p_sequencer.cfg.axi_cfg.r_valid_pct  = $urandom_range(100, 45);
      p_sequencer.cfg.axi_cfg.r_interleave = ($urandom_range(99) < 65);
      p_sequencer.cfg.axi_cfg.aw_ready_pct = $urandom_range(100, 35);
      p_sequencer.cfg.axi_cfg.w_ready_pct  = $urandom_range(100, 45);
      p_sequencer.cfg.axi_cfg.b_delay_min  = $urandom_range(2, 0);
      p_sequencer.cfg.axi_cfg.b_delay_max  = p_sequencer.cfg.axi_cfg.b_delay_min + $urandom_range(6, 0);
      p_sequencer.cfg.a_cfg.ready_pct      = $urandom_range(100, 40);
      p_sequencer.cfg.a_cfg.stall_pct      = ($urandom_range(99) < 35) ? $urandom_range(20, 5) : 0;
      p_sequencer.cfg.a_cfg.max_stall      = $urandom_range(8, 2);
      p_sequencer.cfg.b_cfg.ready_pct      = $urandom_range(100, 40);
      p_sequencer.cfg.b_cfg.stall_pct      = ($urandom_range(99) < 35) ? $urandom_range(20, 5) : 0;
      p_sequencer.cfg.b_cfg.max_stall      = $urandom_range(8, 2);

      // Pick active channel combination (disjoint 16 KiB windows inside 64 KiB L2 so Ch2 writes
      // never overwrite Ch0/Ch1 source data during concurrent runs).
      case ($urandom_range(9))
        0:       mask = 3'b001;
        1:       mask = 3'b010;
        2:       mask = 3'b100;
        3, 4:    mask = 3'b011;
        5, 6:    mask = ($urandom_range(1) ? 3'b101 : 3'b110);
        default: mask = 3'b111;
      endcase

      p_sequencer.axi_slv.clear_err_injection();

      for (int c = 0; c < 3; c++) begin
        if (!mask[c]) continue;
        jobs[c] = dma_job::type_id::create($sformatf("j_%0d_c%0d", iter, c));
        jobs[c].win_base = 32'h2000_0000 + c * 32'h5000;
        jobs[c].win_size = 32'h0000_5000; // 20 KiB per channel (3 x 20 KiB = 60 KiB <= 64 KiB)

        if (allow_zero && ($urandom_range(99) < 8)) begin
          int zmode = $urandom_range(2, 0);
          jobs[c].ch      = c;
          jobs[c].addr    = jobs[c].win_base;
          jobs[c].len     = (zmode == 0) ? 0 : 32;
          jobs[c].cnt1    = (zmode == 1) ? 0 : 2;
          jobs[c].cnt2    = (zmode == 2) ? 0 : 2;
          jobs[c].stride1 = 32;
          jobs[c].stride2 = 64;
          jobs[c].irq_en  = $urandom_range(1, 0);
        end else begin
          bit near_4k   = ($urandom_range(99) < 35);
          bit unalign_a = ($urandom_range(99) < 15);
          if (!jobs[c].randomize() with {
            ch == local::c;
            if (local::near_4k) {
              addr[11:4] inside {[8'hF0:8'hFF]};
              len >= 64;
            }
            if (local::unalign_a) {
              addr[3:0] != 4'b0;
            }
          }) begin
            // Fallback valid constraint without near_4k bias
            if (!jobs[c].randomize() with { ch == local::c; }) begin
              `uvm_fatal("DMA_RAND", $sformatf("failed to randomize ch%0d job", c))
            end
          end
        end

        if (c < 2) begin
          fill_l2_for_job(jobs[c].addr, jobs[c].len, jobs[c].cnt1, jobs[c].stride1,
                          jobs[c].cnt2, jobs[c].stride2, (iter << 8) | c);
          if (allow_err && !jobs[c].is_zero() && ($urandom_range(99) < 10)) begin
            axi_err_mode_e em = axi_err_mode_e'($urandom_range(5, 1));
            bit [1:0] eresp   = $urandom_range(1) ? 2'b11 : 2'b10;
            p_sequencer.axi_slv.set_rd_err(c, em, eresp, 0);
            inj_err[c] = 1'b1;
          end
        end else if (!jobs[c].is_zero()) begin
          dma_exp_burst_t bursts[$];
          bit             any_4k;
          dma_job::predict_bursts(jobs[2].addr, jobs[2].len, jobs[2].cnt1, jobs[2].stride1,
                                  jobs[2].cnt2, jobs[2].stride2, bursts, any_4k);
          if (allow_err && ($urandom_range(99) < 10)) begin
            bit [1:0] eresp = $urandom_range(1) ? 2'b11 : 2'b10;
            p_sequencer.axi_slv.set_wr_err(1'b1, eresp, 0);
            inj_err[2] = 1'b1;
            // Drive only burst 0's beats so C master does not block after Ch2 aborts
            gen_c_beats(bursts[0].len + 1, (iter << 8) | 2, c_beats);
          end else begin
            gen_c_beats(int'(jobs[2].total_beats128()), (iter << 8) | 2, c_beats);
          end
        end else begin
          c_beats.delete();
        end

        cfg_job(jobs[c]);
      end

      // Start selected channels (Ch2 first when present so C master sees tready quickly)
      if (mask[2]) start_ch(2, jobs[2].irq_en);
      if (mask[0]) start_ch(0, jobs[0].irq_en);
      if (mask[1]) start_ch(1, jobs[1].irq_en);

      fork
        begin
          if (mask[2] && c_beats.size() > 0) begin
            send_c_beats(c_beats, c_gap_pct, c_max_gap);
          end
        end
        begin
          // Occasionally poke a random config register while a channel may be BUSY
          if ($urandom_range(99) < 35) begin
            int unsigned rc = $urandom_range(2, 0);
            if (mask[rc]) begin
              bit [4:0] roff = 5'($urandom_range(5, 0) * 4);
              reg_wr_ok(ch_addr(rc, roff), $urandom());
            end
          end
          for (int c = 0; c < 3; c++) begin
            if (!mask[c]) continue;
            wait_ch_end(c, st);
            if (p_sequencer.cfg.tb_vif.rst_n !== 1'b1) break;
            if (inj_err[c]) begin
              if (st !== 32'h4) `uvm_error("DMA_RAND", $sformatf("iter %0d ch%0d expected ERR, got 0x%08h (%s)", iter, c, st, jobs[c].convert2string()))
            end else begin
              if (st !== 32'h2) `uvm_error("DMA_RAND", $sformatf("iter %0d ch%0d expected DONE, got 0x%08h (%s)", iter, c, st, jobs[c].convert2string()))
            end
          end
        end
      join

      if (p_sequencer.cfg.tb_vif.rst_n !== 1'b1) return;

      if (mask[2] && !inj_err[2] && !jobs[2].is_zero()) begin
        verify_l2_written(jobs[2].addr, jobs[2].len, jobs[2].cnt1, jobs[2].stride1,
                          jobs[2].cnt2, jobs[2].stride2, c_beats);
      end

      // Occasionally leave DONE/ERR latched so next START auto-clears it; always clear on last iter
      for (int c = 0; c < 3; c++) begin
        if (mask[c] && (iter == num_jobs - 1 || $urandom_range(99) < 85)) begin
          clear_ch(c, 2'b11);
        end
      end
    end

    // Clear any residual flags at the end
    for (int c = 0; c < 3; c++) clear_ch(c, 2'b11);
    p_sequencer.axi_slv.clear_err_injection();
  endtask

endclass
