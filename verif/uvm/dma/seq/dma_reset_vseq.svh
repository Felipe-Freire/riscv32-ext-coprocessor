// Mid-operation asynchronous reset sequence (DMA-09):
//   - Targeted async resets hitting every active FSM state in RTL mode:
//       * dma_rd_ch: RdReqAr, RdWaitR, RdDrain
//       * dma_wr_ch: WrWaitDat, WrReqAw, WrSendW, WrWaitB
//       * dma_addr_gen: AddrRun
//   - Randomized async mid-transfer resets (works in both RTL and GLS)
//   - Verifies clean post-reset register values, irq_o == 0, and a full 3-channel transfer after
//     every reset.
class dma_reset_vseq extends dma_base_vseq;

  int unsigned num_rand_resets = 6;

  `uvm_object_utils(dma_reset_vseq)

  function new(string name = "dma_reset_vseq");
    super.new(name);
  endfunction

  task automatic do_abort_reset(process p_bg, realtime async_off = 2.3ns);
    if (async_off > 0ns) #(async_off);
    p_sequencer.cfg.tb_vif.rst_n = 1'b0;
    repeat (2) @(negedge p_sequencer.cfg.tb_vif.clk);
    if (p_bg != null && p_bg.status() != process::FINISHED) begin
      p_bg.kill();
    end
    p_sequencer.axil_sqr.stop_sequences();
    p_sequencer.c_sqr.stop_sequences();
    p_sequencer.regmodel.reset();
    p_sequencer.axi_slv.clear_err_injection();
    set_fast_bus();
    repeat ($urandom_range(8, 2)) @(negedge p_sequencer.cfg.tb_vif.clk);
    p_sequencer.cfg.tb_vif.rst_n = 1'b1;
    p_sequencer.cfg.tb_vif.wait_cycles(2);

    // Check post-reset idle outputs & registers
    if (p_sequencer.cfg.tb_vif.cb.irq_o !== 1'b0) begin
      `uvm_error("DMA_RST", "irq_o remained high after reset")
    end
    for (int c = 0; c < 3; c++) begin
      bit [31:0] d;
      reg_rd_ok(ch_addr(c, 5'h00), d);
      if (d !== 32'h0) `uvm_error("DMA_RST", $sformatf("ch%0d ADDR not 0 after reset: 0x%08h", c, d))
      reg_rd_ok(ch_addr(c, 5'h18), d);
      if (d !== 32'h0) `uvm_error("DMA_RST", $sformatf("ch%0d CTRL not 0 after reset: 0x%08h", c, d))
      reg_rd_ok(ch_addr(c, 5'h1C), d);
      if (d !== 32'h0) `uvm_error("DMA_RST", $sformatf("ch%0d STATUS not 0 after reset: 0x%08h", c, d))
    end
  endtask

  task automatic verify_clean_recovery(bit [31:0] tag);
    bit [AXIS_MAX_DW-1:0] c_beats[$];
    bit [31:0] st0, st1, st2;
    set_fast_bus();
    fill_l2_range(32'h2000_0000, 8, tag ^ 32'h1111);
    fill_l2_range(32'h2000_1000, 8, tag ^ 32'h2222);
    gen_c_beats(8, tag ^ 32'h3333, c_beats);
    cfg_ch(0, 32'h2000_0000, 128, 1, 0, 1, 0);
    cfg_ch(1, 32'h2000_1000, 128, 1, 0, 1, 0);
    cfg_ch(2, 32'h2000_2000, 128, 1, 0, 1, 0);
    start_ch(2, 1'b1);
    start_ch(0, 1'b0);
    start_ch(1, 1'b0);
    fork
      send_c_beats(c_beats);
      begin
        wait_ch_end(0, st0);
        wait_ch_end(1, st1);
        wait_ch_end(2, st2);
      end
    join
    if (st0 !== 32'h2 || st1 !== 32'h2 || st2 !== 32'h2) begin
      `uvm_error("DMA_RST", $sformatf("post-reset recovery failed: [%0h,%0h,%0h]", st0, st1, st2))
    end
    verify_l2_written(32'h2000_2000, 128, 1, 0, 1, 0, c_beats);
    clear_ch(0, 2'b11);
    clear_ch(1, 2'b11);
    clear_ch(2, 2'b11);
  endtask

  task body();
    bit [AXIS_MAX_DW-1:0] c_beats[$];

    p_sequencer.cfg.axil_cfg.delays = 1'b0;

    if (!p_sequencer.cfg.gls) begin
      // Targeted 1: Ch0 in RdReqAr (AddrRun active) + Ch2 in WrWaitDat
      set_fast_bus();
      fill_l2_range(32'h2000_0000, 16, 32'h9001);
      p_sequencer.cfg.axi_cfg.ar_ready_pct = 0;
      cfg_ch(0, 32'h2000_0000, 256, 2, 256, 1, 0);
      cfg_ch(2, 32'h2000_2000, 256, 2, 256, 1, 0);
      start_ch(0, 1'b1);
      start_ch(2, 1'b1);
      wait (p_sequencer.cfg.tb_vif.cb.rd_a_state == dma_pkg::RdReqAr &&
            p_sequencer.cfg.tb_vif.cb.wr_c_state == dma_pkg::WrWaitDat);
      p_sequencer.cfg.tb_vif.wait_cycles(2);
      do_abort_reset(null, 2.3ns);
      verify_clean_recovery(32'h9101);

      // Targeted 2: Ch0 in RdWaitR + Ch2 in WrReqAw
      begin
        process pc;
        set_fast_bus();
        fill_l2_range(32'h2000_0000, 16, 32'h9002);
        gen_c_beats(16, 32'h9002, c_beats);
        p_sequencer.cfg.axi_cfg.r_valid_pct  = 0;
        p_sequencer.cfg.axi_cfg.aw_ready_pct = 0;
        cfg_ch(0, 32'h2000_0000, 256, 2, 256, 1, 0);
        cfg_ch(2, 32'h2000_2000, 256, 1, 0,   1, 0);
        start_ch(0, 1'b1);
        start_ch(2, 1'b1);
        fork
          begin
            pc = process::self();
            send_c_beats(c_beats);
          end
        join_none
        wait (p_sequencer.cfg.tb_vif.cb.rd_a_state == dma_pkg::RdWaitR &&
              p_sequencer.cfg.tb_vif.cb.wr_c_state == dma_pkg::WrReqAw);
        p_sequencer.cfg.tb_vif.wait_cycles(2);
        do_abort_reset(pc, 3.7ns);
        verify_clean_recovery(32'h9102);
      end

      // Targeted 3: Ch0 in RdDrain (hold A TREADY=0) + Ch2 in WrSendW (hold WREADY=0)
      begin
        process pc;
        set_fast_bus();
        fill_l2_range(32'h2000_0000, 8, 32'h9003);
        gen_c_beats(8, 32'h9003, c_beats);
        p_sequencer.cfg.a_cfg.ready_pct     = 0;
        p_sequencer.cfg.axi_cfg.w_ready_pct = 0;
        cfg_ch(0, 32'h2000_0000, 128, 1, 0, 1, 0);
        cfg_ch(2, 32'h2000_2000, 128, 1, 0, 1, 0);
        start_ch(0, 1'b1);
        start_ch(2, 1'b1);
        fork
          begin
            pc = process::self();
            send_c_beats(c_beats);
          end
        join_none
        wait (p_sequencer.cfg.tb_vif.cb.rd_a_state == dma_pkg::RdDrain &&
              p_sequencer.cfg.tb_vif.cb.wr_c_state == dma_pkg::WrSendW);
        p_sequencer.cfg.tb_vif.wait_cycles(2);
        do_abort_reset(pc, 6.1ns);
        verify_clean_recovery(32'h9103);
      end

      // Targeted 4: Ch1 in RdWaitR + Ch2 in WrWaitB (slow B response)
      begin
        process pc;
        set_fast_bus();
        fill_l2_range(32'h2000_1000, 8, 32'h9004);
        gen_c_beats(4, 32'h9004, c_beats);
        p_sequencer.cfg.axi_cfg.r_valid_pct = 0;
        p_sequencer.cfg.axi_cfg.b_delay_min = 30;
        p_sequencer.cfg.axi_cfg.b_delay_max = 30;
        cfg_ch(1, 32'h2000_1000, 128, 1, 0, 1, 0);
        cfg_ch(2, 32'h2000_2000, 64,  1, 0, 1, 0);
        start_ch(1, 1'b1);
        start_ch(2, 1'b1);
        fork
          begin
            pc = process::self();
            send_c_beats(c_beats);
          end
        join_none
        wait (p_sequencer.cfg.tb_vif.cb.rd_b_state == dma_pkg::RdWaitR &&
              p_sequencer.cfg.tb_vif.cb.wr_c_state == dma_pkg::WrWaitB);
        p_sequencer.cfg.tb_vif.wait_cycles(2);
        do_abort_reset(pc, 1.8ns);
        verify_clean_recovery(32'h9104);
      end
    end

    // Randomized async resets during active 3-channel traffic + mid-AXIL polling
    for (int unsigned i = 0; i < num_rand_resets; i++) begin
      dma_rand_vseq rv = dma_rand_vseq::type_id::create($sformatf("rst_rv_%0d", i));
      process       p;
      event         started;
      realtime      off_ns;
      rv.num_jobs  = 3;
      rv.allow_err = 1'b0;
      fork
        begin
          p = process::self();
          -> started;
          rv.start(p_sequencer);
        end
      join_none
      wait (started.triggered);
      p_sequencer.cfg.tb_vif.wait_cycles($urandom_range(120, 8));
      off_ns = p_sequencer.cfg.gls ? 0ns : ($urandom_range(70, 10) * 0.1ns);
      do_abort_reset(p, off_ns);
      verify_clean_recovery(32'h9200 + i);
    end
  endtask

endclass
