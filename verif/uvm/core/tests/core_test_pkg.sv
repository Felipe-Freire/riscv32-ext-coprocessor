package core_test_pkg;

  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import mem_model_pkg::*;
  import ibus_agent_pkg::*;
  import obi_agent_pkg::*;
  import irq_agent_pkg::*;
  import core_env_pkg::*;
  import core_seq_pkg::*;

  `include "core_base_test.svh"
  `include "core_stall_test.svh"
  `include "core_irq_test.svh"
  `include "core_buserr_test.svh"
  `include "core_rand_test.svh"

endpackage
