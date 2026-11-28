// Register model of the timer, the DMA and the GPIO of soc_top (rtl/periph/README.md,
// rtl/dma/README.md), kept by uvm_reg_predictor from the AXI4-Lite monitors on their ports: every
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
        r.make_field("value", 32, 0, "RW", 0, '0);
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
