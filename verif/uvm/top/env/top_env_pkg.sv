// Environment of soc_top: images, monitors, scoreboards, register model, co-simulation, coverage,
// and external pin stimulus objects.
package top_env_pkg;

  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import obi_agent_pkg::*;
  import axi_agent_pkg::*;
  import axil_agent_pkg::*;
  import axis_agent_pkg::*;
  import coproc_env_pkg::*;
  import spike_cosim_pkg::*;

  // The Boot ROM words (rtl/mem), which the fetch monitor and Spike need.
  `include "mem_bootrom_rom.svh"

  `include "top_image.svh"
  `include "top_env_cfg.svh"
  `include "top_fetch_monitor.svh"
  `include "top_mem_scoreboard.svh"
  `include "top_route_scoreboard.svh"
  `include "top_dma_scoreboard.svh"
  `include "top_obi_coverage.svh"
  `include "top_gpio_monitor.svh"
  `include "top_regs.svh"
  `include "top_irq_monitor.svh"
  `include "top_cosim.svh"
  `include "top_coverage.svh"
  `include "top_ext_stim.svh"
  `include "top_env.svh"

endpackage
