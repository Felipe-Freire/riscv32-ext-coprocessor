// Configuration object for dma_env.
class dma_env_cfg extends uvm_object;

  virtual dma_tb_if tb_vif;
  axil_agent_cfg    axil_cfg;
  axi_agent_cfg     axi_cfg;
  axis_agent_cfg    a_cfg;
  axis_agent_cfg    b_cfg;
  axis_agent_cfg    c_cfg;

  bit               has_coverage = 1'b1;
  bit               gls          = 1'b0;
  bit [31:0]        mem_base     = 32'h2000_0000;
  bit [31:0]        mem_size     = 32'h0001_0000;  // 64 KiB default L2 window

  `uvm_object_utils(dma_env_cfg)

  function new(string name = "dma_env_cfg");
    super.new(name);
  endfunction

endclass
