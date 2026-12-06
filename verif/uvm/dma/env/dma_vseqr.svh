// Virtual sequencer for dma_top: holds handles to the AXI4-Lite sequencer, C stream sequencer,
// active AXI4 slave driver (memory + error injection), RAL block, scoreboard and coverage.
class dma_vseqr extends uvm_sequencer;

  dma_env_cfg               cfg;
  uvm_sequencer #(axil_item) axil_sqr;
  uvm_sequencer #(axis_item) c_sqr;
  axi_slave_driver          axi_slv;
  dma_reg_block             regmodel;
  dma_scoreboard            scb;
  dma_coverage              cov;

  `uvm_component_utils(dma_vseqr)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

endclass
