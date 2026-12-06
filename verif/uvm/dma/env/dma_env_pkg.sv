package dma_env_pkg;

  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import dma_pkg::*;
  import axil_agent_pkg::*;
  import axi_agent_pkg::*;
  import axis_agent_pkg::*;

  `include "dma_env_cfg.svh"
  `include "dma_job.svh"
  `include "dma_reg_block.svh"
  `include "dma_coverage.svh"
  `include "dma_scoreboard.svh"
  `include "dma_vseqr.svh"
  `include "dma_env.svh"

endpackage
