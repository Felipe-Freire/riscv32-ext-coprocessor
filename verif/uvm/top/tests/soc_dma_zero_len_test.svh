// DMA zero-length / zero-count edge-case test (LEN=0, CNT1=0, CNT2=0 across Ch0..Ch2).
// Verifies immediate DONE without BUSY remaining stuck and zero AXI4 bursts issued.
class soc_dma_zero_len_test extends top_base_test;

  `uvm_component_utils(soc_dma_zero_len_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_dma_zero_len";
  endfunction

  function void check_end();
    if (cfg.gls) return;
    if (env.dma_scb.dma_bursts != 0) begin
      `uvm_error("DMA_ZERO", $sformatf("%0d AXI4 bursts issued for zero-length transfers",
                                       env.dma_scb.dma_bursts))
    end
  endfunction

endclass
