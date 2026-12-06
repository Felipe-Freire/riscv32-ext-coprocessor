package dma_seq_pkg;
  timeunit 1ns;
  timeprecision 1ps;

  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import dma_pkg::*;
  import axil_agent_pkg::*;
  import axi_agent_pkg::*;
  import axis_agent_pkg::*;
  import dma_env_pkg::*;

  `include "dma_base_vseq.svh"
  `include "dma_regs_vseq.svh"
  `include "dma_transfer_vseq.svh"
  `include "dma_streams_vseq.svh"
  `include "dma_arb_concurrent_vseq.svh"
  `include "dma_err_vseq.svh"
  `include "dma_matmul_vseq.svh"
  `include "dma_rand_vseq.svh"
  `include "dma_reset_vseq.svh"

endpackage
