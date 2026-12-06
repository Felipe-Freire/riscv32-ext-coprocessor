// AXI4 agent: monitor of a data-bus port, optional active slave driver, assertions in axi_if.
package axi_agent_pkg;

  import uvm_pkg::*;
  `include "uvm_macros.svh"

  `include "axi_item.svh"
  `include "axi_agent_cfg.svh"
  `include "axi_slave_driver.svh"
  `include "axi_monitor.svh"
  `include "axi_agent.svh"

endpackage
