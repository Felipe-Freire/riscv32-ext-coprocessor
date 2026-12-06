// Simultaneous multi-channel and AR round-robin arbitration / R beat interleaving sequence
// (DMA-05, DMA-10).
class dma_arb_concurrent_vseq extends dma_base_vseq;

  `uvm_object_utils(dma_arb_concurrent_vseq)

  function new(string name = "dma_arb_concurrent_vseq");
    super.new(name);
  endfunction

  task body();
    bit [31:0] st0, st1, st2;
    bit [AXIS_MAX_DW-1:0] c_beats[$];

    set_fast_bus();
    p_sequencer.cfg.axil_cfg.delays = 1'b0;

    // 1. Dual read contention with heavy AR stalls & R beat interleaving (hits ar_prio 0 & 1,
    //    ar_lock_q == 0 & 1, and interleaved RID=0/1 R beats).
    fill_l2_range(32'h2000_0000, 128, 32'hA8B0_0001);
    fill_l2_range(32'h2000_2000, 128, 32'hA8B1_0001);

    p_sequencer.cfg.axi_cfg.ar_ready_pct = 25;
    p_sequencer.cfg.axi_cfg.ar_stall_pct = 45;
    p_sequencer.cfg.axi_cfg.ar_stall_max = 6;
    p_sequencer.cfg.axi_cfg.r_valid_pct  = 70;
    p_sequencer.cfg.axi_cfg.r_interleave = 1'b1;

    cfg_ch(0, 32'h2000_0000, 64, 16, 64, 1, 0); // 16 short bursts -> many AR contentions
    cfg_ch(1, 32'h2000_2000, 64, 16, 64, 1, 0);
    start_ch(0, 1'b1);
    start_ch(1, 1'b1);
    wait_ch_end(0, st0);
    wait_ch_end(1, st1);
    clear_ch(0, 2'b11);
    clear_ch(1, 2'b11);

    // 2. One read channel + write channel (DmaSimulRdWr)
    set_fast_bus();
    p_sequencer.cfg.axi_cfg.aw_ready_pct = 60;
    p_sequencer.cfg.axi_cfg.w_ready_pct  = 70;
    p_sequencer.cfg.axi_cfg.b_delay_min  = 1;
    p_sequencer.cfg.axi_cfg.b_delay_max  = 4;
    fill_l2_range(32'h2000_0000, 32, 32'hA8B2_0001);
    gen_c_beats(32, 32'hA8B2_0002, c_beats);
    cfg_ch(0, 32'h2000_0000, 256, 2, 256, 1, 0);
    cfg_ch(2, 32'h2000_6000, 256, 2, 256, 1, 0);
    start_ch(2, 1'b0);
    start_ch(0, 1'b0);
    fork
      send_c_beats(c_beats, 20, 4);
      begin
        wait_ch_end(0, st0);
        wait_ch_end(2, st2);
      end
    join
    verify_l2_written(32'h2000_6000, 256, 2, 256, 1, 0, c_beats);
    clear_ch(0, 2'b11);
    clear_ch(2, 2'b11);

    // 3. All 3 channels simultaneous (DmaSimulAll3) with 4 KiB splits, odd 8B, interleaving & stalls
    fill_l2_range(32'h2000_0F80, 64, 32'hA8B3_0000);
    fill_l2_range(32'h2000_3FC0, 64, 32'hA8B3_0001);
    gen_c_beats(48, 32'hA8B3_0002, c_beats);

    p_sequencer.cfg.axi_cfg.ar_ready_pct = 40;
    p_sequencer.cfg.axi_cfg.ar_stall_pct = 25;
    p_sequencer.cfg.axi_cfg.r_valid_pct  = 75;
    p_sequencer.cfg.axi_cfg.r_interleave = 1'b1;
    p_sequencer.cfg.axi_cfg.aw_ready_pct = 50;
    p_sequencer.cfg.axi_cfg.w_ready_pct  = 65;
    p_sequencer.cfg.a_cfg.ready_pct      = 65;
    p_sequencer.cfg.b_cfg.ready_pct      = 65;

    cfg_ch(2, 32'h2000_7FC0, 256, 3, 256, 1, 0);
    cfg_ch(0, 32'h2000_0F80, 200, 4, 208, 1, 0); // odd 8B rows crossing 4 KiB
    cfg_ch(1, 32'h2000_3FC0, 128, 6, 128, 1, 0); // crossing 4 KiB
    start_ch(2, 1'b1);
    start_ch(0, 1'b1);
    start_ch(1, 1'b1);
    fork
      send_c_beats(c_beats, 25, 5);
      begin
        wait_ch_end(0, st0);
        wait_ch_end(1, st1);
        wait_ch_end(2, st2);
      end
    join
    // Multi-channel IRQ: all 3 have IRQ_EN=1 and DONE=1; verify irq_o stays high until last clear
    if (p_sequencer.cfg.tb_vif.cb.irq_o !== 1'b1) `uvm_error("DMA_ARB", "irq_o expected 1 (3 pending)")
    clear_ch(0, 2'b11);
    p_sequencer.cfg.tb_vif.wait_cycles(1);
    if (p_sequencer.cfg.tb_vif.cb.irq_o !== 1'b1) `uvm_error("DMA_ARB", "irq_o dropped with 2 pending")
    clear_ch(1, 2'b11);
    p_sequencer.cfg.tb_vif.wait_cycles(1);
    if (p_sequencer.cfg.tb_vif.cb.irq_o !== 1'b1) `uvm_error("DMA_ARB", "irq_o dropped with 1 pending")
    clear_ch(2, 2'b11);
    p_sequencer.cfg.tb_vif.wait_cycles(1);
    if (p_sequencer.cfg.tb_vif.cb.irq_o !== 1'b0) `uvm_error("DMA_ARB", "irq_o stayed high after all cleared")

    verify_l2_written(32'h2000_7FC0, 256, 3, 256, 1, 0, c_beats);
  endtask

endclass
