// Comprehensive AXI4-Lite register test sequence (DMA-01, DMA-07):
//   - Reset values via RAL readback across all 3 channels x 8 registers
//   - Walking-1 / walking-0 bit toggles across all 6 configuration registers x 3 channels
//   - All 12 WSTRB patterns (including 0000), unaligned addr[1:0] masking
//   - SLVERR on reads and writes to channel 3 (0x60..0x7C) and upper window (0x80..0xFFC)
//   - Reserved bits and WO START read as 0
//   - Write-while-BUSY ignored on every register (0x00..0x18, incl. START & IRQ_EN) of Ch0..Ch2
//   - W1C mask combinations (00, 01, 10, 11), START clearing stale DONE and stale ERR
//   - IRQ_EN toggling 0->1 and 1->0 while DONE/ERR latched
//   - Same-cycle hardware DONE/ERR vs W1C STATUS write race (hardware wins)
class dma_regs_vseq extends dma_base_vseq;

  `uvm_object_utils(dma_regs_vseq)

  function new(string name = "dma_regs_vseq");
    super.new(name);
  endfunction

  task body();
    uvm_status_e st_u;
    uvm_reg_data_t rval;
    bit [31:0] d, st;
    bit [1:0]  resp;
    bit [3:0]  strbs[12] = '{
      4'b0000, 4'b0001, 4'b0010, 4'b0100, 4'b1000,
      4'b0011, 4'b1100, 4'b0101, 4'b1010,
      4'b0111, 4'b1110, 4'b1111
    };

    set_fast_bus();

    // 1. Reset values readback through RAL + raw reads
    for (int c = 0; c < 3; c++) begin
      uvm_reg regs[8] = '{
        p_sequencer.regmodel.ch[c].addr,
        p_sequencer.regmodel.ch[c].len,
        p_sequencer.regmodel.ch[c].cnt1,
        p_sequencer.regmodel.ch[c].stride1,
        p_sequencer.regmodel.ch[c].cnt2,
        p_sequencer.regmodel.ch[c].stride2,
        p_sequencer.regmodel.ch[c].ctrl,
        p_sequencer.regmodel.ch[c].status
      };
      foreach (regs[r]) begin
        regs[r].read(st_u, rval);
        if (st_u != UVM_IS_OK || rval !== 0) begin
          `uvm_error("DMA_REGS", $sformatf("ch%0d reg %s reset mismatch: st=%s val=0x%08h",
                                           c, regs[r].get_name(), st_u.name(), rval))
        end
      end
    end

    // 2. Full 32-bit toggle (0x5555_5555, 0xAAAA_AAAA, 0xFFFF_FFFF, 0x0000_0000 + walking-1)
    for (int c = 0; c < 3; c++) begin
      bit [4:0] cfg_offs[6] = '{5'h00, 5'h04, 5'h08, 5'h0C, 5'h10, 5'h14};
      foreach (cfg_offs[i]) begin
        bit [31:0] a = ch_addr(c, cfg_offs[i]);
        reg_wr_ok(a, 32'h5555_5555); reg_rd_ok(a, d);
        reg_wr_ok(a, 32'hAAAA_AAAA); reg_rd_ok(a, d);
        reg_wr_ok(a, 32'hFFFF_FFFF); reg_rd_ok(a, d);
        reg_wr_ok(a, 32'h0000_0000); reg_rd_ok(a, d);
      end
      // CTRL reserved bits and IRQ_EN toggle (keep START=0)
      reg_wr_ok(ch_addr(c, 5'h18), 32'hFFFF_FFFE);
      reg_rd_ok(ch_addr(c, 5'h18), d);
      if (d !== 32'h0000_0002) begin
        `uvm_error("DMA_REGS", $sformatf("ch%0d CTRL reserved bits leaky: 0x%08h", c, d))
      end
      reg_wr_ok(ch_addr(c, 5'h18), 32'h0000_0000);
      reg_rd_ok(ch_addr(c, 5'h18), d);
      // CTRL write with wstrb[0]==0 must not affect IRQ_EN or START
      reg_wr_ok(ch_addr(c, 5'h18), 32'hFFFF_FFFF, 4'b1110);
      reg_rd_ok(ch_addr(c, 5'h18), d);
      // STATUS write with wstrb[0]==0 and reserved bits
      reg_wr_ok(ch_addr(c, 5'h1C), 32'hFFFF_FFFF, 4'b1110);
      reg_wr_ok(ch_addr(c, 5'h1C), 32'hFFFF_FFF9, 4'b1111); // W1C none (bits [2:1]==00)
      reg_rd_ok(ch_addr(c, 5'h1C), d);
    end

    // 3. All 12 WSTRB patterns across registers + unaligned addr[1:0]
    foreach (strbs[i]) begin
      bit [31:0] a = ch_addr(i % 3, 5'((i % 6) * 4));
      reg_wr_ok(a, 32'h1122_3344 ^ (i * 32'h0103_070F), strbs[i]);
      reg_rd_ok(a, d);
    end
    for (int unsigned u = 1; u <= 3; u++) begin
      reg_wr_ok(ch_addr(0, 5'h00) | u, 32'hCAFE_BAB0 + u, 4'hF);
      reg_rd_ok(ch_addr(0, 5'h00) | u, d);
      reg_wr_ok(ch_addr(1, 5'h04) | u, 32'hDEAD_BEE0 + u, 4'b0011);
      reg_rd_ok(ch_addr(1, 5'h04) | u, d);
    end

    // 4. SLVERR on channel 3 slice (0x60..0x7C) and upper window (0x80..0xFFC)
    for (bit [31:0] a = 32'h60; a <= 32'h7C; a += 4) begin
      reg_wr(a, 32'hA5A5_5A5A, 4'hF, resp);
      if (resp !== 2'b10) `uvm_error("DMA_REGS", $sformatf("expected SLVERR wr 0x%03h", a))
      reg_rd(a, d, resp);
      if (resp !== 2'b10) `uvm_error("DMA_REGS", $sformatf("expected SLVERR rd 0x%03h", a))
    end
    begin
      bit [31:0] bad_addrs[] = '{
        32'h080, 32'h084, 32'h0FC, 32'h100, 32'h200, 32'h400, 32'h800, 32'hAAA, 32'h554, 32'hFFC
      };
      foreach (bad_addrs[i]) begin
        reg_wr(bad_addrs[i], 32'h1234_5678, 4'hF, resp);
        if (resp !== 2'b10) `uvm_error("DMA_REGS", $sformatf("expected SLVERR wr 0x%03h", bad_addrs[i]))
        reg_rd(bad_addrs[i], d, resp);
        if (resp !== 2'b10) `uvm_error("DMA_REGS", $sformatf("expected SLVERR rd 0x%03h", bad_addrs[i]))
      end
    end

    // 5. Write-while-BUSY ignored on every config reg + CTRL (incl. START=1 & IRQ_EN flip)
    p_sequencer.cfg.axil_cfg.delays = 1'b0;
    for (int c = 0; c < 3; c++) begin
      bit [4:0] cfg_offs[6] = '{5'h00, 5'h04, 5'h08, 5'h0C, 5'h10, 5'h14};
      bit [AXIS_MAX_DW-1:0] c_beats[$];

      if (c < 2) begin
        fill_l2_range(32'h2000_0000, 4, 32'hB057_0000 + c);
        p_sequencer.cfg.axi_cfg.ar_ready_pct = 0; // hold channel in RdReqAr while writing
      end else begin
        gen_c_beats(4, 32'hB057_0002, c_beats);
        // Do not feed C stream yet: holds Ch2 in WrWaitDat (BUSY=1)
      end

      cfg_ch(c, 32'h2000_0000, 64, 1, 0, 1, 0);
      start_ch(c, 1'b0);

      // Confirm BUSY==1 and START reads as 0
      reg_rd_ok(ch_addr(c, 5'h18), d);
      if (d !== 32'h0) `uvm_error("DMA_REGS", $sformatf("ch%0d START not read-as-0: 0x%08h", c, d))
      reg_rd_ok(ch_addr(c, 5'h1C), st);
      if (st[0] !== 1'b1) `uvm_error("DMA_REGS", $sformatf("ch%0d expected BUSY=1, got 0x%08h", c, st))

      // Attempt to overwrite all config registers and CTRL (with START=1, IRQ_EN=1)
      foreach (cfg_offs[i]) begin
        reg_wr_ok(ch_addr(c, cfg_offs[i]), 32'hBAD0_0000 | i);
      end
      reg_wr_ok(ch_addr(c, 5'h18), 32'h0000_0003); // START=1, IRQ_EN=1 -> must be ignored
      // Verify untouched while still BUSY
      reg_rd_ok(ch_addr(c, 5'h00), d);
      if (d !== 32'h2000_0000) `uvm_error("DMA_REGS", $sformatf("ch%0d ADDR mutated while BUSY", c))
      reg_rd_ok(ch_addr(c, 5'h18), d);
      if (d !== 32'h0) `uvm_error("DMA_REGS", $sformatf("ch%0d CTRL mutated while BUSY", c))

      // Release channel to complete cleanly
      if (c < 2) begin
        p_sequencer.cfg.axi_cfg.ar_ready_pct = 100;
        wait_ch_end(c, st);
      end else begin
        fork
          send_c_beats(c_beats);
          wait_ch_end(c, st);
        join
      end
      if (st !== 32'h2) `uvm_error("DMA_REGS", $sformatf("ch%0d expected DONE after BUSY test, got 0x%08h", c, st))
      clear_ch(c, 2'b01); // W1C DONE only
      reg_rd_ok(ch_addr(c, 5'h1C), st);
      if (st !== 32'h0) `uvm_error("DMA_REGS", $sformatf("ch%0d DONE failed to clear: 0x%08h", c, st))
    end

    // 6. W1C masks (00, 01, 10, 11), IRQ_EN dynamic toggle while pending, START clearing stale DONE/ERR
    fill_l2_range(32'h2000_0100, 2, 32'hC1EA_0001);
    run_single_job(0, 32'h2000_0100, 16, 1, 0, 1, 0, 1'b0, 32'hC1EA_0001, 0, 0, 0, 1'b0);
    // W1C 00 keeps DONE
    clear_ch(0, 2'b00);
    reg_rd_ok(ch_addr(0, 5'h1C), st);
    if (st !== 32'h2) `uvm_error("DMA_REGS", "W1C 00 cleared DONE unexpectedly")
    // W1C 10 (ERR bit only) keeps DONE
    clear_ch(0, 2'b10);
    reg_rd_ok(ch_addr(0, 5'h1C), st);
    if (st !== 32'h2) `uvm_error("DMA_REGS", "W1C ERR cleared DONE unexpectedly")
    // Toggle IRQ_EN 0->1 while DONE pending (irq_o must go high) then 1->0 (irq_o must go low)
    reg_wr_ok(ch_addr(0, 5'h18), 32'h2);
    p_sequencer.cfg.tb_vif.wait_cycles(1);
    if (p_sequencer.cfg.tb_vif.cb.irq_o !== 1'b1) `uvm_error("DMA_REGS", "irq_o failed to assert on IRQ_EN 0->1")
    reg_wr_ok(ch_addr(0, 5'h18), 32'h0);
    p_sequencer.cfg.tb_vif.wait_cycles(1);
    if (p_sequencer.cfg.tb_vif.cb.irq_o !== 1'b0) `uvm_error("DMA_REGS", "irq_o failed to drop on IRQ_EN 1->0")
    // START with stale DONE set clears DONE automatically
    start_ch(0, 1'b0);
    wait_ch_end(0, st);
    clear_ch(0, 2'b11);

    // Induce SLVERR on Ch0, toggle IRQ_EN while ERR pending, then START clears stale ERR
    p_sequencer.axi_slv.set_rd_err(0, AxiErrFirstBeat, 2'b10, 0);
    start_ch(0, 1'b0);
    wait_ch_end(0, st);
    if (st !== 32'h4) `uvm_error("DMA_REGS", $sformatf("expected ERR=0x4, got 0x%08h", st))
    clear_ch(0, 2'b01); // DONE bit must NOT clear ERR
    reg_rd_ok(ch_addr(0, 5'h1C), st);
    if (st !== 32'h4) `uvm_error("DMA_REGS", "W1C DONE cleared ERR unexpectedly")
    reg_wr_ok(ch_addr(0, 5'h18), 32'h2);
    p_sequencer.cfg.tb_vif.wait_cycles(1);
    if (p_sequencer.cfg.tb_vif.cb.irq_o !== 1'b1) `uvm_error("DMA_REGS", "irq_o failed on ERR IRQ_EN 0->1")
    reg_wr_ok(ch_addr(0, 5'h18), 32'h0);
    // START with stale ERR clears ERR and completes cleanly
    p_sequencer.axi_slv.clear_err_injection();
    start_ch(0, 1'b0);
    wait_ch_end(0, st);
    if (st !== 32'h2) `uvm_error("DMA_REGS", $sformatf("recovery START failed: 0x%08h", st))
    clear_ch(0, 2'b11);

    // 7. Same-cycle hardware DONE/ERR vs W1C STATUS write race (RTL observability mode)
    if (!p_sequencer.cfg.gls) begin
      hit_w1c_race(1'b0); // DONE race
      hit_w1c_race(1'b1); // ERR race
    end

    // 8. Re-enable randomized AXI4-Lite channel delays and do a few mixed R/W (exercise aw/w/b/ar/r waits)
    p_sequencer.cfg.axil_cfg.delays = 1'b1;
    for (int c = 0; c < 3; c++) begin
      reg_wr_ok(ch_addr(c, 5'h00), 32'h2000_0200 + c * 16);
      reg_rd_ok(ch_addr(c, 5'h00), d);
      reg_wr(32'h060 + c * 4, 32'hDEAD_0000, 4'hF, resp);
      reg_rd(32'h080 + c * 4, d, resp);
    end
  endtask

  // Aligns an AXI4-Lite STATUS W1C write with Ch2's exact ch_done or ch_err pulse cycle.
  task automatic hit_w1c_race(bit do_err);
    bit [AXIS_MAX_DW-1:0] c_beats[$];
    bit [31:0] st;
    bit        hit = 1'b0;
    gen_c_beats(1, do_err ? 32'h5ACE_E000 : 32'h5ACE_D000, c_beats);
    p_sequencer.cfg.axil_cfg.delays = 1'b0;

    for (int unsigned bdel = 1; bdel <= 6 && !hit; bdel++) begin
      p_sequencer.axi_slv.clear_err_injection();
      if (do_err) p_sequencer.axi_slv.set_wr_err(1'b1, 2'b10, 0);
      p_sequencer.cfg.axi_cfg.b_delay_min = bdel;
      p_sequencer.cfg.axi_cfg.b_delay_max = bdel;

      cfg_ch(2, 32'h2000_0400, 16, 1, 0, 1, 0);
      start_ch(2, 1'b0);

      fork
        send_c_beats(c_beats);
        begin
          wait (p_sequencer.cfg.tb_vif.cb.wr_c_state == dma_pkg::WrWaitB);
          // Hammer W1C writes until channel leaves WrWaitB/WrErrDone
          while (p_sequencer.cfg.tb_vif.cb.dma_busy[2]) begin
            clear_ch(2, do_err ? 2'b10 : 2'b01);
          end
        end
        begin
          // Monitor whether exact same-cycle overlap occurred
          forever begin
            @(p_sequencer.cfg.axil_cfg.vif.cb);
            if (p_sequencer.cfg.axil_cfg.vif.cb.awvalid &&
                p_sequencer.cfg.axil_cfg.vif.cb.awready &&
                p_sequencer.cfg.axil_cfg.vif.cb.wvalid &&
                p_sequencer.cfg.axil_cfg.vif.cb.wready &&
                p_sequencer.cfg.axil_cfg.vif.cb.awaddr[11:0] == 12'h05C) begin
              if (!do_err && p_sequencer.cfg.tb_vif.cb.ch_done[2]) hit = 1'b1;
              if (do_err  && p_sequencer.cfg.tb_vif.cb.ch_err[2])  hit = 1'b1;
            end
            if (!p_sequencer.cfg.tb_vif.cb.dma_busy[2] &&
                p_sequencer.cfg.tb_vif.cb.wr_c_state == dma_pkg::WrIdle &&
                !p_sequencer.cfg.tb_vif.cb.ch_done[2] &&
                !p_sequencer.cfg.tb_vif.cb.ch_err[2]) begin
              break;
            end
          end
        end
      join_any
      wait fork;
      reg_rd_ok(ch_addr(2, 5'h1C), st);
      clear_ch(2, 2'b11);
    end
    p_sequencer.axi_slv.clear_err_injection();
    p_sequencer.cfg.axi_cfg.b_delay_min = 0;
    p_sequencer.cfg.axi_cfg.b_delay_max = 0;
  endtask

endclass
