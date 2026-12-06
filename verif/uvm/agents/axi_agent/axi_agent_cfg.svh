typedef enum int {
  AxiErrNone      = 0,
  AxiErrFirstBeat = 1,
  AxiErrMidBeat   = 2,
  AxiErrLastBeat  = 3,
  AxiErrAllBeats  = 4,
  AxiErrRandBeat  = 5
} axi_err_mode_e;

class axi_agent_cfg extends uvm_object;

  virtual axi_if          vif;
  uvm_active_passive_enum is_active = UVM_PASSIVE;

  // Active AXI4 slave memory model knobs (used only when is_active == UVM_ACTIVE).
  bit          check_range        = 1'b1;
  bit [31:0]   mem_base           = 32'h2000_0000;
  bit [31:0]   mem_size           = 32'h0001_0000;  // 64 KiB default L2 window
  int unsigned max_outstanding_rd = 4;
  int unsigned max_outstanding_wr = 4;
  int unsigned ar_ready_pct       = 100;
  int unsigned ar_stall_pct       = 0;
  int unsigned ar_stall_max       = 6;
  int unsigned r_valid_pct        = 100;
  bit          r_interleave       = 1'b0;
  int unsigned aw_ready_pct       = 100;
  int unsigned w_ready_pct        = 100;
  int unsigned b_delay_min        = 0;
  int unsigned b_delay_max        = 0;

  `uvm_object_utils(axi_agent_cfg)

  function new(string name = "axi_agent_cfg");
    super.new(name);
  endfunction

endclass
