// OBI agent: monitor of a data port, optional responder (UVM_ACTIVE), protocol assertions in obi_if.
package obi_agent_pkg;

  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import mem_model_pkg::*;

  `include "obi_item.svh"
  `include "obi_agent_cfg.svh"
  `include "obi_driver.svh"
  `include "obi_monitor.svh"
  `include "obi_seq_lib.svh"
  `include "obi_agent.svh"

endpackage
