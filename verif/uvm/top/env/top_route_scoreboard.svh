// Routing of the core data port (BUS-01 to BUS-04): every access the core makes must reach the
// target its address decodes to in soc_pkg, unchanged, and the core must get that target's
// answer:
//
//   D-TCM window          the D-TCM port of the demux: same address, byte enables, data
//   L2 window             the core bridge on the data crossbar: one beat of the full bus (the bridge
//                         sends every access as size 16 at its 16-byte row), the word in its lane,
//                         WSTRB from the byte enables (BUS-02)
//   peripheral window     that peripheral's AXI4-Lite port (BUS-03); SLVERR becomes err
//   rest of the control   no port (DECERR from the control crossbar): err
//   window
//   anywhere else         no port (the demux answers): err, the Boot ROM and the I-TCM included
//
// Accesses and port transactions are matched in order per target, whichever monitor reports
// first; nothing may be left unmatched at the end. cg_bus covers the targets, sizes, responses and
// changes of target between consecutive accesses. Reset-aware for mid-operation resets.
`uvm_analysis_imp_decl(_core)
`uvm_analysis_imp_decl(_tcm)
`uvm_analysis_imp_decl(_bridge)

typedef enum int {
  RtDtcm,
  RtL2,
  RtTimer,
  RtDma,
  RtCoproc,
  RtGpio,
  RtDecerr,
  RtNone
} top_route_e;

typedef enum int {
  TrSame,
  TrDtcmL2,
  TrL2Dtcm,
  TrDtcmPeriph,
  TrPeriphDtcm,
  TrL2Periph,
  TrPeriphL2,
  TrPeriphPeriph,
  TrOther
} top_route_trans_e;

class top_route_scoreboard extends uvm_component;

  uvm_analysis_imp_core #(obi_item, top_route_scoreboard)   core_export;
  uvm_analysis_imp_tcm #(obi_item, top_route_scoreboard)    dtcm_export;
  uvm_analysis_imp_bridge #(axi_item, top_route_scoreboard) axi_export;

  top_env_cfg cfg;

  obi_item  exp_q[RtNone+1][$];   // core accesses waiting for their port transaction
  obi_item  dtcm_q[$];
  axi_item  axi_q[$];
  axil_item periph_q[4][$];       // indexed by CTRL_SLV_*
  int unsigned accesses[RtNone+1];
  int unsigned errors_seen;

  // Coverage
  top_route_e       target, prev_target;
  bit               has_prev;
  top_route_trans_e trans;
  bit               we, err;
  int unsigned      size;

  covergroup cg_bus;
    option.per_instance = 1;
    cp_target: coverpoint target;
    cp_we:     coverpoint we;
    cp_size:   coverpoint size { bins b1 = {1}; bins b2 = {2}; bins b4 = {4}; }
    cp_err:    coverpoint err;
    x_target_kind: cross cp_target, cp_we;
    x_size: cross cp_target, cp_size {
      ignore_bins no_target = binsof(cp_target) intersect {RtDecerr, RtNone};
    }
    x_resp: cross cp_target, cp_err {
      illegal_bins mem_err = binsof(cp_target) intersect {RtDtcm, RtL2} && binsof(cp_err) intersect {1};
      illegal_bins none_ok = binsof(cp_target) intersect {RtDecerr, RtNone} && binsof(cp_err) intersect {0};
    }
    cp_change: coverpoint trans {
      bins dtcm_l2       = {TrDtcmL2};
      bins l2_dtcm       = {TrL2Dtcm};
      bins dtcm_periph   = {TrDtcmPeriph};
      bins periph_dtcm   = {TrPeriphDtcm};
      bins l2_periph     = {TrL2Periph};
      bins periph_l2     = {TrPeriphL2};
      bins periph_periph = {TrPeriphPeriph};
    }
  endgroup

  `uvm_component_utils(top_route_scoreboard)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_bus = new();
    cg_bus.set_inst_name({get_full_name(), ".cg_bus"});
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    core_export = new("core_export", this);
    dtcm_export = new("dtcm_export", this);
    axi_export  = new("axi_export", this);
  endfunction

  task run_phase(uvm_phase phase);
    forever begin
      @(negedge cfg.tb_vif.rst_n);
      foreach (exp_q[r]) exp_q[r].delete();
      dtcm_q.delete();
      axi_q.delete();
      foreach (periph_q[p]) periph_q[p].delete();
      has_prev = 1'b0;
    end
  endtask

  static function bit is_periph(top_route_e r);
    return (r == RtTimer || r == RtDma || r == RtCoproc || r == RtGpio);
  endfunction

  static function top_route_trans_e classify_trans(top_route_e a, top_route_e b);
    if (a == b) return TrSame;
    if (a == RtDtcm && b == RtL2)        return TrDtcmL2;
    if (a == RtL2   && b == RtDtcm)      return TrL2Dtcm;
    if (a == RtDtcm && is_periph(b))     return TrDtcmPeriph;
    if (is_periph(a) && b == RtDtcm)     return TrPeriphDtcm;
    if (a == RtL2   && is_periph(b))     return TrL2Periph;
    if (is_periph(a) && b == RtL2)       return TrPeriphL2;
    if (is_periph(a) && is_periph(b))    return TrPeriphPeriph;
    return TrOther;
  endfunction

  static function top_route_e route(bit [31:0] a);
    if (a >= soc_pkg::DTCM_BASE && a < soc_pkg::DTCM_BASE + soc_pkg::DTCM_SIZE) return RtDtcm;
    if (a >= soc_pkg::L2_BASE && a < soc_pkg::L2_BASE + soc_pkg::L2_SIZE) return RtL2;
    if (a >= soc_pkg::TIMER_BASE && a < soc_pkg::TIMER_BASE + soc_pkg::PERIPH_SIZE) return RtTimer;
    if (a >= soc_pkg::DMA_BASE && a < soc_pkg::DMA_BASE + soc_pkg::PERIPH_SIZE) return RtDma;
    if (a >= soc_pkg::COPROC_BASE && a < soc_pkg::COPROC_BASE + soc_pkg::PERIPH_SIZE) return RtCoproc;
    if (a >= soc_pkg::GPIO_BASE && a < soc_pkg::GPIO_BASE + soc_pkg::PERIPH_SIZE) return RtGpio;
    if (a >= soc_pkg::CTRL_BASE && a < soc_pkg::CTRL_BASE + soc_pkg::CTRL_SIZE) return RtDecerr;
    return RtNone;
  endfunction

  static function int unsigned periph_index(top_route_e r);
    case (r)
      RtTimer:  return soc_pkg::CTRL_SLV_TIMER;
      RtDma:    return soc_pkg::CTRL_SLV_DMA;
      RtCoproc: return soc_pkg::CTRL_SLV_COPROC;
      default:  return soc_pkg::CTRL_SLV_GPIO;
    endcase
  endfunction

  function void write_core(obi_item t);
    top_route_e r = route(t.addr);
    accesses[r]++;
    if (t.err) errors_seen++;
    target = r;
    we     = t.we;
    err    = t.err;
    size   = t.size();
    trans  = has_prev ? classify_trans(prev_target, r) : TrOther;
    if (cfg.has_coverage) cg_bus.sample();
    prev_target = r;
    has_prev    = 1'b1;
    if (r == RtDecerr || r == RtNone) begin
      if (!t.err) begin
        `uvm_error("ROUTE", $sformatf("%s: no target there (%s), but no err", t.convert2string(),
                                      r.name()))
      end
      return;
    end
    exp_q[r].push_back(t);
    try_match(r);
  endfunction

  function void write_tcm(obi_item t);
    dtcm_q.push_back(t);
    try_match(RtDtcm);
  endfunction

  function void write_bridge(axi_item t);
    axi_q.push_back(t);
    try_match(RtL2);
  endfunction

  function void write_periph(int unsigned idx, axil_item t);
    periph_q[idx].push_back(t);
    case (idx)
      soc_pkg::CTRL_SLV_TIMER:  try_match(RtTimer);
      soc_pkg::CTRL_SLV_DMA:    try_match(RtDma);
      soc_pkg::CTRL_SLV_COPROC: try_match(RtCoproc);
      default:                  try_match(RtGpio);
    endcase
  endfunction

  function void try_match(top_route_e r);
    while (exp_q[r].size() != 0) begin
      obi_item c = exp_q[r][0];
      if (r == RtDtcm) begin
        if (dtcm_q.size() == 0) return;
        check_dtcm(c, dtcm_q.pop_front());
      end else if (r == RtL2) begin
        if (axi_q.size() == 0) return;
        check_l2(c, axi_q.pop_front());
      end else begin
        int unsigned p = periph_index(r);
        if (periph_q[p].size() == 0) return;
        check_periph(c, r, periph_q[p].pop_front());
      end
      void'(exp_q[r].pop_front());
    end
  endfunction

  function void fail(obi_item c, string what);
    `uvm_error("ROUTE", $sformatf("%s -> %s", c.convert2string(), what))
  endfunction

  function bit [31:0] be_mask(bit [3:0] be);
    return {{8{be[3]}}, {8{be[2]}}, {8{be[1]}}, {8{be[0]}}};
  endfunction

  function void check_dtcm(obi_item c, obi_item p);
    if (p.addr != c.addr || p.we != c.we || p.be != c.be ||
        (c.we && (p.wdata & be_mask(c.be)) != (c.wdata & be_mask(c.be)))) begin
      fail(c, $sformatf("D-TCM port saw %s", p.convert2string()));
    end else if (c.err != p.err || (!c.we && c.rdata !== p.rdata)) begin
      fail(c, $sformatf("D-TCM answered %s", p.convert2string()));
    end
  endfunction

  function void check_l2(obi_item c, axi_item p);
    int unsigned lane = c.addr[3:2];
    bit [15:0]   strb = 16'(c.be) << (4 * lane);
    bit          is_w = p.kind == AxiWrite;
    if (p.len != 0 || p.addr[31:4] != c.addr[31:4] || is_w != c.we) begin
      fail(c, $sformatf("core bridge sent %s", p.convert2string()));
      return;
    end
    if (c.we && (p.strb[0] != strb ||
                 (p.data[0][32 * lane +: 32] & be_mask(c.be)) != (c.wdata & be_mask(c.be)))) begin
      fail(c, $sformatf("core bridge wrote strb 0x%04h data 0x%08h", p.strb[0],
                        p.data[0][32 * lane +: 32]));
    end
    if (c.err != p.error()) fail(c, $sformatf("L2 answered %s", p.convert2string()));
    if (!c.we && !c.err && c.rdata !== p.data[0][32 * lane +: 32]) begin
      fail(c, $sformatf("L2 returned 0x%08h", p.data[0][32 * lane +: 32]));
    end
  endfunction

  function void check_periph(obi_item c, top_route_e r, axil_item p);
    bit is_w = p.kind == AxilWrite;
    if (p.addr[31:2] != c.addr[31:2] || is_w != c.we ||
        (c.we && (p.strb != c.be ||
                  (p.data & be_mask(c.be)) != (c.wdata & be_mask(c.be))))) begin
      fail(c, $sformatf("%s port saw %s", r.name(), p.convert2string()));
    end else if (c.err != (p.resp != 2'b00)) begin
      fail(c, $sformatf("%s answered resp %0d", r.name(), p.resp));
    end else if (!c.we && !c.err && c.rdata !== p.data) begin
      fail(c, $sformatf("%s returned 0x%08h", r.name(), p.data));
    end
  endfunction

  function void check_phase(uvm_phase phase);
    int unsigned left = dtcm_q.size() + axi_q.size();
    foreach (exp_q[r]) left += exp_q[r].size();
    foreach (periph_q[p]) left += periph_q[p].size();
    if (left != 0) begin
      `uvm_error("ROUTE", $sformatf({"%0d accesses or port transactions left unmatched (core ",
                                     "D-TCM/L2/periph %0d/%0d/%0d, ports %0d/%0d)"}, left,
                                    exp_q[RtDtcm].size(), exp_q[RtL2].size(),
                                    exp_q[RtTimer].size() + exp_q[RtDma].size() +
                                    exp_q[RtCoproc].size() + exp_q[RtGpio].size(), dtcm_q.size(),
                                    axi_q.size()))
    end
  endfunction

  function void report_phase(uvm_phase phase);
    string s = "";
    foreach (accesses[r]) begin
      top_route_e e = top_route_e'(r);
      s = {s, $sformatf(" %s %0d", e.name(), accesses[r])};
    end
    `uvm_info("ROUTE", $sformatf("core accesses:%s; %0d answered err", s, errors_seen), UVM_LOW)
    if (cfg.has_coverage) begin
      `uvm_info("COV", $sformatf("cg_bus %.1f %%", cg_bus.get_coverage()), UVM_LOW)
    end
  endfunction

endclass

// Forwards the transactions of one peripheral port to the routing scoreboard with its index.
class top_periph_tap extends uvm_subscriber #(axil_item);

  top_route_scoreboard scb;
  int unsigned         idx;

  `uvm_component_utils(top_periph_tap)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void write(axil_item t);
    scb.write_periph(idx, t);
  endfunction

endclass
