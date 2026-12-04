// SYS-13 / DMA-01..03 / DMA-06: DMA zero-length starts, IRQ_EN on Ch0 & Ch1, 4 KiB boundary
// crossing on all 3 channels, 3D strides/counts, BUSY write protection, partial WSTRB, and SLVERR.
class soc_dma_3d_test extends top_base_test;

  `uvm_component_utils(soc_dma_3d_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_dma_3d";
  endfunction

  function void check_end();
    if (cfg.gls) return;
    if (env.dma_scb.splits_4k == 0) begin
      `uvm_error("DMA_3D", "no 4 KiB AXI4 burst boundary split observed on DMA")
    end
    if (env.dma_scb.busy_wr_attempts == 0) begin
      `uvm_error("DMA_3D", "no DMA register write attempt while BUSY observed")
    end
    if (env.dma_scb.reg_slverrs < 4) begin
      `uvm_error("DMA_3D", $sformatf("only %0d DMA register SLVERRs observed, expected >= 4",
                                     env.dma_scb.reg_slverrs))
    end
    if (env.cop_scb.jobs != 6) begin
      `uvm_error("DMA_3D", $sformatf("%0d coprocessor jobs checked, expected 6", env.cop_scb.jobs))
    end
  endfunction

endclass
