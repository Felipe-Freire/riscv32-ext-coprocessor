// T27: boot (SYS-01, BUS-05). The Boot ROM runs from the reset vector, jumps to the I-TCM and
// leaves the state soc_boot checks. +BOOT_TRAP: the program then raises an ECALL, which only the
// ROM handles, and the run must end with the ROM's code for it, 0x0BAD_000B.
class soc_boot_test extends top_base_test;

  top_fetch_item first_fetch, first_itcm;

  `uvm_component_utils(soc_boot_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    required_prog = "soc_boot";
    if ($test$plusargs("BOOT_TRAP")) cfg.expect_code = 31'h0BAD_000B;
  endfunction

  function void prepare();
    if ($test$plusargs("BOOT_TRAP")) write_args(0, 0, 0, 1, 0);
  endfunction

  uvm_analysis_imp #(top_fetch_item, soc_boot_test) fetch_export;

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    fetch_export = new("fetch_export", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    if (!cfg.gls) env.fetch_mon.ap.connect(fetch_export);
  endfunction

  function void write(top_fetch_item t);
    if (first_fetch == null) first_fetch = t;
    if (first_itcm == null && t.addr == soc_pkg::ITCM_BASE) first_itcm = t;
  endfunction

  function void check_end();
    if (cfg.gls) return;   // needs the monitors
    if (first_fetch == null || first_fetch.addr != soc_pkg::BOOT_ROM_BASE) begin
      `uvm_error("BOOT", "the first fetch was not at the reset vector 0x0000_0000")
    end
    if (first_itcm == null) begin
      `uvm_error("BOOT", "the core never fetched the start of the I-TCM")
    end else if (env.fetch_mon.rom_fetches < 6) begin
      `uvm_error("BOOT", $sformatf("only %0d fetches from the Boot ROM", env.fetch_mon.rom_fetches))
    end else begin
      `uvm_info("BOOT", $sformatf("Boot ROM -> I-TCM at cycle %0d", first_itcm.cycle), UVM_LOW)
    end
  endfunction

endclass
