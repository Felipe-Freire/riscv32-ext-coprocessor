// AXI4 error handling, isolation, IRQ and recovery sequence (DMA-06, DMA-07):
//   - SLVERR (2'b10) and DECERR (2'b11, injected & out-of-range) on all 3 channels x IRQ_EN={0,1}
//   - All read error beat positions: single-beat, first-beat, mid-beat, last-beat, all-beats
//   - Multi-burst abort on burst #1 (remaining bursts must NOT be issued)
//   - Read error while A/B stream is backpressured (TREADY=0 after beat 0 buffered -> checks
//     AXI4-Stream TVALID/TDATA stability under error abort)
//   - Error isolation: one channel gets SLVERR/DECERR while the other two complete OK
//   - Recovery: clean OKAY transfer immediately after both SLVERR and DECERR on all 3 channels
class dma_err_vseq extends dma_base_vseq;

  `uvm_object_utils(dma_err_vseq)

  function new(string name = "dma_err_vseq");
    super.new(name);
  endfunction

  task body();
    bit [31:0] st, st0, st1, st2;
    bit [AXIS_MAX_DW-1:0] c_beats[$];

    set_fast_bus();
    p_sequencer.cfg.axil_cfg.delays = 1'b0;

    // 1. Read error positions on Ch0 & Ch1 + SLVERR/DECERR x IRQ_EN={0,1} + recovery
    for (int c = 0; c < 2; c++) begin
      bit [31:0] base = 32'h2000_0000 + c * 32'h1000;
      fill_l2_range(base, 48, 32'hE000 + c);

      // Single-beat SLVERR, IRQ_EN=0 -> recover
      p_sequencer.axi_slv.set_rd_err(c, AxiErrFirstBeat, 2'b10, 0);
      cfg_ch(c, base, 16, 1, 0, 1, 0);
      start_ch(c, 1'b0);
      wait_ch_end(c, st);
      if (st !== 32'h4) `uvm_error("DMA_ERR", $sformatf("ch%0d single SLVERR got 0x%08h", c, st))
      if (p_sequencer.cfg.tb_vif.cb.irq_o !== 1'b0) `uvm_error("DMA_ERR", "irq_o high with IRQ_EN=0")
      clear_ch(c, 2'b11);
      p_sequencer.axi_slv.clear_err_injection();
      run_single_job(c, base, 32, 1, 0, 1, 0, 1'b0, 32'hE100 + c);

      // Multi-beat first-beat SLVERR (abort mid-job: 3 bursts configured, err on burst 0)
      p_sequencer.axi_slv.set_rd_err(c, AxiErrFirstBeat, 2'b10, 0);
      cfg_ch(c, base, 768, 1, 0, 1, 0);
      start_ch(c, 1'b1);
      wait_ch_end(c, st);
      if (st !== 32'h4) `uvm_error("DMA_ERR", $sformatf("ch%0d first-beat SLVERR got 0x%08h", c, st))
      if (p_sequencer.cfg.tb_vif.cb.irq_o !== 1'b1) `uvm_error("DMA_ERR", "irq_o low on ERR IRQ_EN=1")
      clear_ch(c, 2'b11);

      // Multi-beat mid-beat SLVERR on burst #1 (burst #0 completes OK)
      p_sequencer.axi_slv.set_rd_err(c, AxiErrMidBeat, 2'b10, 1);
      cfg_ch(c, base, 768, 1, 0, 1, 0);
      start_ch(c, 1'b0);
      wait_ch_end(c, st);
      if (st !== 32'h4) `uvm_error("DMA_ERR", $sformatf("ch%0d mid-beat SLVERR got 0x%08h", c, st))
      clear_ch(c, 2'b11);

      // Multi-beat last-beat DECERR
      p_sequencer.axi_slv.set_rd_err(c, AxiErrLastBeat, 2'b11, 0);
      cfg_ch(c, base, 128, 2, 128, 1, 0);
      start_ch(c, 1'b1);
      wait_ch_end(c, st);
      if (st !== 32'h4) `uvm_error("DMA_ERR", $sformatf("ch%0d last-beat DECERR got 0x%08h", c, st))
      clear_ch(c, 2'b11);

      // Multi-beat all-beats DECERR via unmapped out-of-range address -> recover
      p_sequencer.axi_slv.clear_err_injection();
      cfg_ch(c, 32'h3000_0000 + c * 32'h100, 64, 2, 64, 1, 0);
      start_ch(c, 1'b1);
      wait_ch_end(c, st);
      if (st !== 32'h4) `uvm_error("DMA_ERR", $sformatf("ch%0d unmapped DECERR got 0x%08h", c, st))
      clear_ch(c, 2'b11);
      run_single_job(c, base, 48, 1, 0, 1, 0, 1'b1, 32'hE200 + c);

      // Read error while A/B stream is backpressured (TREADY=0 after beat 0 arrives in FIFO):
      // catches AXI4-Stream TVALID drop violations (axis_if::hold) on RdWaitR -> RdErrDone.
      begin
        axis_agent_cfg scfg = (c == 0) ? p_sequencer.cfg.a_cfg : p_sequencer.cfg.b_cfg;
        scfg.ready_pct = 0;
        scfg.stall_pct = 0;
        p_sequencer.axi_slv.set_rd_err(c, AxiErrLastBeat, 2'b10, 0);
        cfg_ch(c, base, 64, 1, 0, 1, 0); // 4-beat burst: beats 0..2 OKAY, beat 3 SLVERR+RLAST
        start_ch(c, 1'b0);
        p_sequencer.cfg.tb_vif.wait_cycles(16); // let RLAST+SLVERR arrive while TREADY==0
        scfg.ready_pct = 100;                   // release so stalled consumer cannot hang
        wait_ch_end(c, st);
        if (st !== 32'h4) `uvm_error("DMA_ERR", $sformatf("ch%0d stalled-stream SLVERR got 0x%08h", c, st))
        clear_ch(c, 2'b11);
        p_sequencer.axi_slv.clear_err_injection();
        run_single_job(c, base, 32, 1, 0, 1, 0, 1'b0, 32'hE250 + c);
      end
    end

    // 2. Write errors on Ch2: SLVERR (IRQ=0,1), DECERR (injected & unmapped), multi-burst abort + recovery
    // Single-burst SLVERR, IRQ_EN=0 -> recover
    gen_c_beats(4, 32'hE300, c_beats);
    p_sequencer.axi_slv.set_wr_err(1'b1, 2'b10, 0);
    cfg_ch(2, 32'h2000_4000, 64, 1, 0, 1, 0);
    start_ch(2, 1'b0);
    fork
      send_c_beats(c_beats);
      wait_ch_end(2, st);
    join
    if (st !== 32'h4) `uvm_error("DMA_ERR", $sformatf("ch2 SLVERR got 0x%08h", st))
    clear_ch(2, 2'b11);
    p_sequencer.axi_slv.clear_err_injection();
    run_single_job(2, 32'h2000_4000, 64, 1, 0, 1, 0, 1'b0, 32'hE301);

    // Multi-burst Ch2 job (2 bursts = 32 beats), abort on burst #0 (SLVERR, IRQ_EN=1):
    // send only burst #0's 16 beats so C stream completes cleanly when Ch2 aborts.
    gen_c_beats(16, 32'hE302, c_beats);
    p_sequencer.axi_slv.set_wr_err(1'b1, 2'b10, 0);
    cfg_ch(2, 32'h2000_4100, 512, 1, 0, 1, 0);
    start_ch(2, 1'b1);
    fork
      send_c_beats(c_beats);
      wait_ch_end(2, st);
    join
    if (st !== 32'h4) `uvm_error("DMA_ERR", $sformatf("ch2 multi-burst SLVERR got 0x%08h", st))
    if (p_sequencer.cfg.tb_vif.cb.irq_o !== 1'b1) `uvm_error("DMA_ERR", "ch2 ERR irq_o low")
    clear_ch(2, 2'b11);

    // Unmapped out-of-range DECERR on Ch2 -> recover
    p_sequencer.axi_slv.clear_err_injection();
    gen_c_beats(2, 32'hE303, c_beats);
    cfg_ch(2, 32'h3000_8000, 32, 1, 0, 1, 0);
    start_ch(2, 1'b1);
    fork
      send_c_beats(c_beats);
      wait_ch_end(2, st);
    join
    if (st !== 32'h4) `uvm_error("DMA_ERR", $sformatf("ch2 unmapped DECERR got 0x%08h", st))
    clear_ch(2, 2'b11);
    run_single_job(2, 32'h2000_4200, 64, 1, 0, 1, 0, 1'b1, 32'hE304);

    // 3. Error isolation across all 3 simultaneous channels (fail_ch = 0, 1, 2)
    for (int fail_ch = 0; fail_ch < 3; fail_ch++) begin
      p_sequencer.axi_slv.clear_err_injection();
      fill_l2_range(32'h2000_0000, 32, 32'hE400 + fail_ch);
      fill_l2_range(32'h2000_1000, 32, 32'hE410 + fail_ch);
      gen_c_beats((fail_ch == 2) ? 16 : 32, 32'hE420 + fail_ch, c_beats);

      if (fail_ch == 0) p_sequencer.axi_slv.set_rd_err(0, AxiErrMidBeat, 2'b10, 0);
      if (fail_ch == 1) p_sequencer.axi_slv.set_rd_err(1, AxiErrLastBeat, 2'b11, 0);
      if (fail_ch == 2) p_sequencer.axi_slv.set_wr_err(1'b1, 2'b11, 0);

      p_sequencer.cfg.axi_cfg.r_interleave = 1'b1;
      cfg_ch(0, 32'h2000_0000, 512, 1, 0, 1, 0);
      cfg_ch(1, 32'h2000_1000, 512, 1, 0, 1, 0);
      cfg_ch(2, 32'h2000_5000, 512, 1, 0, 1, 0);
      start_ch(2, 1'b1);
      start_ch(0, 1'b1);
      start_ch(1, 1'b1);
      fork
        send_c_beats(c_beats);
        begin
          wait_ch_end(0, st0);
          wait_ch_end(1, st1);
          wait_ch_end(2, st2);
        end
      join
      if (st0 !== ((fail_ch == 0) ? 32'h4 : 32'h2))
        `uvm_error("DMA_ERR", $sformatf("iso fail_ch=%0d: ch0 got 0x%08h", fail_ch, st0))
      if (st1 !== ((fail_ch == 1) ? 32'h4 : 32'h2))
        `uvm_error("DMA_ERR", $sformatf("iso fail_ch=%0d: ch1 got 0x%08h", fail_ch, st1))
      if (st2 !== ((fail_ch == 2) ? 32'h4 : 32'h2))
        `uvm_error("DMA_ERR", $sformatf("iso fail_ch=%0d: ch2 got 0x%08h", fail_ch, st2))
      if (fail_ch != 2) verify_l2_written(32'h2000_5000, 512, 1, 0, 1, 0, c_beats);
      clear_ch(0, 2'b11);
      clear_ch(1, 2'b11);
      clear_ch(2, 2'b11);
    end
    p_sequencer.axi_slv.clear_err_injection();
  endtask

endclass
