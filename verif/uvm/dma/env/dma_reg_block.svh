// UVM Register Abstraction Layer (RAL) for dma_top (rtl/dma/README.md):
// 3 channels x 8 32-bit registers at offset 0x20 * ch.
// Configuration registers use four byte fields (b0..b3) so partial WSTRB writes update the mirror
// cleanly. dma_reg_predictor honors DMA BUSY write-ignore semantics.

class dma_byte_reg extends uvm_reg;

  uvm_reg_field b[4];

  `uvm_object_utils(dma_byte_reg)

  function new(string name = "dma_byte_reg");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    for (int i = 0; i < 4; i++) begin
      b[i] = uvm_reg_field::type_id::create($sformatf("b%0d", i), , get_full_name());
      b[i].configure(this, 8, 8 * i, "RW", 0, 8'h00, 1, 1, 1);
    end
  endfunction

endclass

class dma_ctrl_reg extends uvm_reg;

  rand uvm_reg_field start;
  rand uvm_reg_field irq_en;

  `uvm_object_utils(dma_ctrl_reg)

  function new(string name = "dma_ctrl_reg");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    start = uvm_reg_field::type_id::create("start", , get_full_name());
    start.configure(this, 1, 0, "WO", 1, 1'b0, 1, 1, 0);
    irq_en = uvm_reg_field::type_id::create("irq_en", , get_full_name());
    irq_en.configure(this, 1, 1, "RW", 0, 1'b0, 1, 1, 0);
  endfunction

endclass

class dma_status_reg extends uvm_reg;

  uvm_reg_field busy;
  uvm_reg_field done;
  uvm_reg_field err;

  `uvm_object_utils(dma_status_reg)

  function new(string name = "dma_status_reg");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    busy = uvm_reg_field::type_id::create("busy", , get_full_name());
    busy.configure(this, 1, 0, "RO", 1, 1'b0, 1, 0, 0);
    done = uvm_reg_field::type_id::create("done", , get_full_name());
    done.configure(this, 1, 1, "W1C", 1, 1'b0, 1, 1, 0);
    err = uvm_reg_field::type_id::create("err", , get_full_name());
    err.configure(this, 1, 2, "W1C", 1, 1'b0, 1, 1, 0);
  endfunction

endclass

class dma_ch_reg_file extends uvm_reg_file;

  dma_byte_reg   addr;
  dma_byte_reg   len;
  dma_byte_reg   cnt1;
  dma_byte_reg   stride1;
  dma_byte_reg   cnt2;
  dma_byte_reg   stride2;
  dma_ctrl_reg   ctrl;
  dma_status_reg status;

  `uvm_object_utils(dma_ch_reg_file)

  function new(string name = "dma_ch_reg_file");
    super.new(name);
  endfunction

  function void build(uvm_reg_block parent, uvm_reg_map map, uvm_reg_addr_t base);
    addr = dma_byte_reg::type_id::create("addr", , get_full_name());
    addr.configure(parent, this); addr.build(); map.add_reg(addr, base + 'h00, "RW");

    len = dma_byte_reg::type_id::create("len", , get_full_name());
    len.configure(parent, this); len.build(); map.add_reg(len, base + 'h04, "RW");

    cnt1 = dma_byte_reg::type_id::create("cnt1", , get_full_name());
    cnt1.configure(parent, this); cnt1.build(); map.add_reg(cnt1, base + 'h08, "RW");

    stride1 = dma_byte_reg::type_id::create("stride1", , get_full_name());
    stride1.configure(parent, this); stride1.build(); map.add_reg(stride1, base + 'h0C, "RW");

    cnt2 = dma_byte_reg::type_id::create("cnt2", , get_full_name());
    cnt2.configure(parent, this); cnt2.build(); map.add_reg(cnt2, base + 'h10, "RW");

    stride2 = dma_byte_reg::type_id::create("stride2", , get_full_name());
    stride2.configure(parent, this); stride2.build(); map.add_reg(stride2, base + 'h14, "RW");

    ctrl = dma_ctrl_reg::type_id::create("ctrl", , get_full_name());
    ctrl.configure(parent, this); ctrl.build(); map.add_reg(ctrl, base + 'h18, "RW");

    status = dma_status_reg::type_id::create("status", , get_full_name());
    status.configure(parent, this); status.build(); map.add_reg(status, base + 'h1C, "RW");
  endfunction

endclass

class dma_reg_block extends uvm_reg_block;

  dma_ch_reg_file ch[3];

  `uvm_object_utils(dma_reg_block)

  function new(string name = "dma_reg_block");
    super.new(name, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    default_map = create_map("map", 'h0, 4, UVM_LITTLE_ENDIAN, 1);
    for (int i = 0; i < 3; i++) begin
      ch[i] = dma_ch_reg_file::type_id::create($sformatf("ch%0d", i), , get_full_name());
      ch[i].configure(this, null, "");
      ch[i].build(this, default_map, 'h20 * i);
    end
    default_map.set_check_on_read(0); // dma_scoreboard checks every read cycle-accurately
    lock_model();
  endfunction

endclass

// Predictor that skips mirror updates when a write hits a BUSY DMA channel (DMA-01).
class dma_reg_predictor extends uvm_reg_predictor #(axil_item);

  dma_env_cfg cfg;
  bit [2:0]   wr_busy_q[$];

  `uvm_component_utils(dma_reg_predictor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    if (cfg == null || cfg.gls || cfg.tb_vif == null || cfg.axil_cfg == null) return;
    forever begin
      @(cfg.axil_cfg.vif.cb);
      if (cfg.axil_cfg.vif.cb.rst_ni !== 1'b1 || cfg.axil_cfg.vif.rst_ni !== 1'b1) begin
        wr_busy_q.delete();
        if (map != null && map.get_parent() != null) map.get_parent().reset();
      end else if (cfg.axil_cfg.vif.cb.awvalid && cfg.axil_cfg.vif.cb.awready) begin
        wr_busy_q.push_back(cfg.tb_vif.cb.dma_busy);
      end
    end
  endtask

  virtual function void write(axil_item tr);
    bit [11:0]   off     = {tr.addr[11:2], 2'b00};
    int unsigned ch      = off[6:5];
    bit [4:0]    reg_off = off[4:0];
    if (tr.kind == AxilWrite) begin
      bit [2:0] busy_at_wr = (!cfg.gls && wr_busy_q.size() != 0) ? wr_busy_q.pop_front() : 3'b000;
      if (tr.resp != 2'b00 || off[11:7] != 5'd0 || ch >= 3) return;
      if (reg_off != 5'h1C && busy_at_wr[ch]) return;
    end else begin
      if (tr.resp != 2'b00 || off[11:7] != 5'd0 || ch >= 3) return;
    end
    super.write(tr);
  endfunction

endclass
