// Tests of soc_top, one per line of the verification plan (docs/verif/verification-plan.md, table
// 7): each runs one program of sw/tests, which verif/uvm/top/top.mk picks for make sim UVM=top.
package top_test_pkg;

  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import obi_agent_pkg::*;
  import axi_agent_pkg::*;
  import axil_agent_pkg::*;
  import axis_agent_pkg::*;
  import coproc_env_pkg::*;
  import top_env_pkg::*;

  `include "top_base_test.svh"
  `include "soc_boot_test.svh"
  `include "soc_program_test.svh"
  `include "soc_cosim_test.svh"
  `include "soc_faults_test.svh"
  `include "soc_timer_test.svh"
  `include "soc_gpio_test.svh"
  `include "soc_matmul_base_test.svh"
  `include "soc_matmul_poll_test.svh"
  `include "soc_matmul_irq_test.svh"
  `include "soc_watchdog_test.svh"
  `include "soc_concurrent_test.svh"
  `include "soc_dma_err_test.svh"
  `include "soc_dma_3d_test.svh"
  `include "soc_dma_zero_len_test.svh"
  `include "soc_bus_stress_test.svh"
  `include "soc_irq_stress_test.svh"
  `include "soc_cop_stress_test.svh"
  `include "soc_reset_test.svh"
  `include "soc_gpio_ext_test.svh"
  `include "soc_l2_bank_stress_test.svh"

endpackage
