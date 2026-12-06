// Every instruction word the core fetches, against what the fetch path must return (BUS-05,
// BUS-06, SYS-01): the Boot ROM (mem_bootrom_rom.svh), the program loaded in the I-TCM, or err
// with 0 outside both. A response is checked one cycle after its request; fetch_sva checks that it
// holds while the request is low. Publishes each fetch, for the boot test and the coverage.
class top_fetch_item extends uvm_object;

  bit [31:0] addr;
  bit [31:0] rdata;
  bit        err;
  longint unsigned cycle;

  `uvm_object_utils(top_fetch_item)

  function new(string name = "top_fetch_item");
    super.new(name);
  endfunction

endclass

class top_fetch_monitor extends uvm_monitor;

  top_env_cfg                         cfg;
  uvm_analysis_port #(top_fetch_item) ap;
  int unsigned                        fetches, rom_fetches, faults;

  `uvm_component_utils(top_fetch_monitor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
  endfunction

  function void expected(bit [31:0] a, output bit [31:0] word, output bit err);
    err  = 1'b0;
    if (a >= soc_pkg::BOOT_ROM_BASE && a < soc_pkg::BOOT_ROM_BASE + soc_pkg::BOOT_ROM_SIZE) begin
      word = (a[11:2] < BootRomWords) ? BootRomData[a[11:2]] : 32'h0;
    end else if (cfg.itcm.contains(a)) begin
      word = cfg.itcm.read_word(a);
    end else begin
      word = 32'h0;
      err  = 1'b1;
    end
  endfunction

  task run_phase(uvm_phase phase);
    bit        pending = 1'b0;
    bit [31:0] addr, exp_word;
    bit        exp_err;
    top_fetch_item t;
    forever begin
      @(cfg.fetch_vif.cb);
      if (cfg.fetch_vif.cb.rst_ni !== 1'b1) begin
        pending = 1'b0;
        continue;
      end
      if (pending) begin
        expected(addr, exp_word, exp_err);
        t       = top_fetch_item::type_id::create("t");
        t.addr  = addr;
        t.rdata = cfg.fetch_vif.cb.rdata;
        t.err   = cfg.fetch_vif.cb.err;
        t.cycle = cfg.tb_vif.cycles;
        fetches++;
        if (exp_err) faults++;
        else if (addr < soc_pkg::BOOT_ROM_SIZE) rom_fetches++;
        if (t.rdata !== exp_word || t.err !== exp_err) begin
          `uvm_error("FETCH", $sformatf("fetch 0x%08h: 0x%08h err %b, expected 0x%08h err %b",
                                        addr, t.rdata, t.err, exp_word, exp_err))
        end
        ap.write(t);
      end
      pending = cfg.fetch_vif.cb.req;
      addr    = cfg.fetch_vif.cb.addr;
    end
  endtask

  function void report_phase(uvm_phase phase);
    `uvm_info("FETCH", $sformatf("%0d fetches checked: %0d from the Boot ROM, %0d faults", fetches,
                                 rom_fetches, faults), UVM_LOW)
  endfunction

endclass
