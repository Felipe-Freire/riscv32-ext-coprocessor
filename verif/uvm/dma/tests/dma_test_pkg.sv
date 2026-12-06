package dma_test_pkg;

  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import dma_pkg::*;
  import axil_agent_pkg::*;
  import axi_agent_pkg::*;
  import axis_agent_pkg::*;
  import dma_env_pkg::*;
  import dma_seq_pkg::*;

  `include "dma_base_test.svh"
  `include "dma_regs_test.svh"
  `include "dma_zero_len_test.svh"
  `include "dma_addr_4k_test.svh"
  `include "dma_streams_test.svh"
  `include "dma_arb_concurrent_test.svh"
  `include "dma_err_test.svh"
  `include "dma_matmul_pattern_test.svh"
  `include "dma_rand_test.svh"
  `include "dma_reset_test.svh"

endpackage
