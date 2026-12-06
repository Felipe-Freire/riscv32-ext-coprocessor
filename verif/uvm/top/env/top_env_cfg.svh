// Configuration of top_env: the interfaces, the agent configurations, the program and the checks.
class top_env_cfg extends uvm_object;

  virtual top_tb_if     tb_vif;
  virtual top_bd_if     bd_vif;
  virtual top_fetch_if  fetch_vif;
  virtual top_irq_if    irq_vif;
  virtual top_retire_if retire_vif;

  obi_agent_cfg  core_obi_cfg;
  obi_agent_cfg  dtcm_obi_cfg;
  axi_agent_cfg  core_axi_cfg;
  axi_agent_cfg  dma_axi_cfg;
  axi_agent_cfg  l2_axi_cfg[soc_pkg::DATA_NUM_SLV];
  axil_agent_cfg periph_cfg[soc_pkg::CTRL_NUM_SLV];  // indexed by CTRL_SLV_*
  coproc_env_cfg cop_cfg;                            // A, B, C streams and the coprocessor port

  // Gate level: only the pins exist, so only the end of the test is checked.
  bit gls = 1'b0;
  // Lock-step co-simulation of the core against Spike (top_cosim).
  bit has_cosim = 1'b1;
  bit has_coverage = 1'b1;

  // Program: build/sw/soc/<name>, images <prog>.itcm.hex, .dtcm.hex, .l2.hex.
  string prog;
  string prog_name;
  top_image itcm, dtcm, l2;

  // The code the program must end with on the GPIO (0: pass), and how long it may take.
  bit [30:0]       expect_code = '0;
  longint unsigned max_cycles  = 20_000_000;

  `uvm_object_utils(top_env_cfg)

  function new(string name = "top_env_cfg");
    super.new(name);
  endfunction

endclass
