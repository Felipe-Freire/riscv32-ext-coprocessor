// Register model of the timer, the DMA and the GPIO of soc_top (rtl/periph/README.md,
// rtl/dma/README.md), kept by top_reg_predictor from the AXI4-Lite monitors on their ports: every
// read of a field that is not volatile is checked against the mirror (check_on_read). The
// coprocessor registers are not here: coproc_scoreboard checks each access to them against its
// model. Registers software may write by byte are made of byte fields, which the predictor updates
// from WSTRB.

class top_reg extends uvm_reg;

  `uvm_object_utils(top_reg)

  function new(string name = "top_reg");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  function void make_field(string name, int unsigned size, int unsigned lsb, string access,
                          bit is_volatile, uvm_reg_data_t reset);
    uvm_reg_field f = uvm_reg_field::type_id::create(name, , get_full_name());
    f.configure(this, size, lsb, access, is_volatile, reset, 1, 0, 0);
  endfunction

  // A 32-bit register as four byte fields.
  function void make_bytes(string access, bit is_volatile, bit [31:0] reset);
    for (int b = 0; b < 4; b++) make_field($sformatf("b%0d", b), 8, 8 * b, access, is_volatile,
                                          reset[8 * b +: 8]);
  endfunction

endclass

class top_reg_block extends uvm_reg_block;

  static const string DmaCfgRegs[6] = '{"addr", "len", "cnt1", "stride1", "cnt2", "stride2"};

  `uvm_object_utils(top_reg_block)

  function new(string name = "top_reg_block");
    super.new(name, UVM_NO_COVERAGE);
  endfunction

  function top_reg add_reg(uvm_reg_map map, string name, uvm_reg_addr_t offset);
    top_reg r = top_reg::type_id::create(name, , get_full_name());
    r.configure(this);
    map.add_reg(r, offset, "RW");
    return r;
  endfunction

  virtual function void build();
    uvm_reg_map map;
    top_reg     r;
    default_map = create_map("map", soc_pkg::TIMER_BASE, 4, UVM_LITTLE_ENDIAN, 1);
    map = default_map;

    r = add_reg(map, "mtime_lo", 'h0);
    r.make_bytes("RW", 1, '0);
    r = add_reg(map, "mtime_hi", 'h4);
    r.make_bytes("RW", 1, '0);
    r = add_reg(map, "mtimecmp_lo", 'h8);
    r.make_bytes("RW", 0, '1);
    r = add_reg(map, "mtimecmp_hi", 'hC);
    r.make_bytes("RW", 0, '1);

    for (int ch = 0; ch < 3; ch++) begin
      uvm_reg_addr_t base = soc_pkg::DMA_BASE - soc_pkg::TIMER_BASE + 'h20 * ch;
      foreach (DmaCfgRegs[i]) begin
        r = add_reg(map, $sformatf("dma%0d_%s", ch, DmaCfgRegs[i]), base + 4 * i);
        r.make_bytes("RW", 0, '0);
      end
      r = add_reg(map, $sformatf("dma%0d_ctrl", ch), base + 'h18);
      r.make_field("start", 1, 0, "WO", 0, 0);
      r.make_field("irq_en", 1, 1, "RW", 0, 0);
      r = add_reg(map, $sformatf("dma%0d_status", ch), base + 'h1C);
      r.make_field("busy", 1, 0, "RO", 1, 0);
      r.make_field("done", 1, 1, "W1C", 1, 0);
      r.make_field("err", 1, 2, "W1C", 1, 0);
    end

    r = add_reg(map, "gpio_out", soc_pkg::GPIO_BASE - soc_pkg::TIMER_BASE);
    r.make_bytes("RW", 0, '0);
    r = add_reg(map, "gpio_in", soc_pkg::GPIO_BASE - soc_pkg::TIMER_BASE + 'h4);
    r.make_field("value", 32, 0, "RO", 1, '0);

    map.set_check_on_read(1);
    lock_model();
  endfunction

endclass

// Predictor aware of DMA BUSY write-protection (DMA-01): writes to a busy DMA channel's
// configuration/CTRL registers complete with OKAY on AXI4-Lite but are ignored by dma_regs.sv,
// so they must not update the RAL mirror.
class top_reg_predictor extends uvm_reg_predictor #(axil_item);

  top_env_cfg cfg;
  bit [2:0]   wr_busy_q[$];

  `uvm_component_utils(top_reg_predictor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    virtual axil_if dma_vif;
    if (cfg == null || cfg.tb_vif == null || cfg.periph_cfg[soc_pkg::CTRL_SLV_DMA] == null) return;
    dma_vif = cfg.periph_cfg[soc_pkg::CTRL_SLV_DMA].vif;
    forever begin
      @(dma_vif.cb);
      if (dma_vif.cb.rst_ni !== 1'b1 || dma_vif.rst_ni !== 1'b1) begin
        wr_busy_q.delete();
      end else if (dma_vif.cb.awvalid && dma_vif.cb.awready) begin
        wr_busy_q.push_back(cfg.tb_vif.cb.dma_busy);
      end
    end
  endtask

  virtual function void write(axil_item tr);
    if (tr.kind == AxilWrite &&
        tr.addr >= soc_pkg::DMA_BASE && tr.addr < soc_pkg::DMA_BASE + 32'h1000) begin
      bit [2:0]    busy_at_wr = (wr_busy_q.size() != 0) ? wr_busy_q.pop_front() : 3'b000;
      bit [11:0]   off        = {tr.addr[11:2], 2'b00};
      int unsigned ch         = off[6:5];
      bit [4:0]    reg_off    = off[4:0];
      if (tr.resp == 2'b00 && off[11:7] == 5'd0 && ch < 3 && reg_off != 5'h1C && busy_at_wr[ch]) begin
        // Ignored by RTL while channel was BUSY at wr_fire: keep the previous mirror value.
        return;
      end
    end
    super.write(tr);
  endfunction

endclass
