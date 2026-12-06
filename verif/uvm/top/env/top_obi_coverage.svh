// OBI core data-port functional coverage (cg_obi, verification plan Table 6):
//   - grant wait and response wait latencies (D-TCM 1 cycle, L2/peripherals 2-4 cycles,
//     contention >= 5 cycles);
//   - read/write x OKAY/error;
//   - all legal byte-enable patterns (byte 0..3, halfword lo/hi, full word);
//   - L2 128-bit beat lanes (addr[3:2] = 0..3) x access size x read/write (BUS-02).
class top_obi_coverage extends uvm_subscriber #(obi_item);

  top_env_cfg  cfg;
  int unsigned gnt_wait, rsp_wait, size, l2_lane;
  bit          we, err;
  bit [3:0]    be;

  covergroup cg_obi;
    option.per_instance = 1;
    cp_gnt_wait: coverpoint gnt_wait {
      bins zero      = {0};      // D-TCM, peripherals, L2 reads, unmapped
      bins l2_wr     = {2};      // uncontended L2 write through axi_from_mem -> axi_xbar
      bins contended = {[3:$]};  // L2 write stalled by DMA Bank 1 burst contention
    }
    cp_rsp_wait: coverpoint rsp_wait {
      bins c1      = {1};
      bins c2_4    = {[2:4]};
      bins c5_plus = {[5:$]};
    }
    cp_we:   coverpoint we { bins read = {0}; bins write = {1}; }
    cp_err:  coverpoint err { bins okay = {0}; bins fault = {1}; }
    x_we_err: cross cp_we, cp_err;
    cp_be:   coverpoint be {
      bins b0   = {4'b0001};
      bins b1   = {4'b0010};
      bins b2   = {4'b0100};
      bins b3   = {4'b1000};
      bins h_lo = {4'b0011};
      bins h_hi = {4'b1100};
      bins word = {4'b1111};
    }
  endgroup

  covergroup cg_obi_l2_lanes;
    option.per_instance = 1;
    cp_lane: coverpoint l2_lane { bins l0 = {0}; bins l1 = {1}; bins l2 = {2}; bins l3 = {3}; }
    cp_size: coverpoint size { bins b1 = {1}; bins b2 = {2}; bins b4 = {4}; }
    cp_we:   coverpoint we { bins read = {0}; bins write = {1}; }
    x_lane_size_we: cross cp_lane, cp_size, cp_we;
  endgroup

  `uvm_component_utils(top_obi_coverage)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_obi          = new(); cg_obi.set_inst_name({get_full_name(), ".cg_obi"});
    cg_obi_l2_lanes = new(); cg_obi_l2_lanes.set_inst_name({get_full_name(), ".cg_obi_l2_lanes"});
  endfunction

  function void write(obi_item t);
    if (cfg != null && !cfg.has_coverage) return;
    gnt_wait = t.gnt_wait;
    rsp_wait = t.rsp_wait;
    we       = t.we;
    err      = t.err;
    be       = t.be;
    size     = t.size();
    cg_obi.sample();
    if (!t.err && t.addr >= soc_pkg::L2_BASE && t.addr < soc_pkg::L2_BASE + soc_pkg::L2_SIZE) begin
      l2_lane = t.addr[3:2];
      cg_obi_l2_lanes.sample();
    end
  endfunction

  function void report_phase(uvm_phase phase);
    if (cfg != null && cfg.has_coverage) begin
      `uvm_info("COV", $sformatf("cg_obi %.1f %%, cg_obi_l2_lanes %.1f %%",
                                 cg_obi.get_coverage(), cg_obi_l2_lanes.get_coverage()), UVM_LOW)
    end
  endfunction

endclass
