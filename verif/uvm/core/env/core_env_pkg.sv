package core_env_pkg;

  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import mem_model_pkg::*;
  import ibus_agent_pkg::*;
  import obi_agent_pkg::*;
  import irq_agent_pkg::*;
  import rvfi_agent_pkg::*;
  import spike_cosim_pkg::*;

  `include "core_decode.svh"
  `include "core_env_cfg.svh"
  `include "core_sw_monitor.svh"
  `include "core_scoreboard.svh"
  `include "core_coverage.svh"
  `include "core_vseqr.svh"
  `include "core_env.svh"

endpackage
