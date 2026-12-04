// SYS-09 / DMA-05 / DMA-06: DMA AXI4 error handling (DECERR on Ch0, Ch1, Ch2, polled and
// interrupt-driven, simultaneous Ch0+Ch1 IRQ hold) and clean matmul recovery on soc_top.
class soc_dma_err_test extends top_base_test;

  `uvm_component_utils(soc_dma_err_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_dma_err";
  endfunction

  function void check_end();
    if (cfg.gls) return;
    if (env.dma_scb.dma_decerrs < 6) begin
      `uvm_error("DMA_ERR", $sformatf("only %0d DMA DECERR bursts observed, expected >= 6",
                                      env.dma_scb.dma_decerrs))
    end
    if (env.irq_mon.taken_external < 4) begin
      `uvm_error("DMA_ERR", $sformatf("only %0d external interrupts taken, expected >= 4",
                                      env.irq_mon.taken_external))
    end
    if (env.cop_scb.jobs != 3) begin
      `uvm_error("DMA_ERR", $sformatf("%0d coprocessor jobs checked, expected 3", env.cop_scb.jobs))
    end
  endfunction

endclass
