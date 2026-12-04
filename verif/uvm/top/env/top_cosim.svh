// Lock-step co-simulation of the core of soc_top against Spike (SYS-06), through spike_cosim_pkg
// (verif/models/riscv). Each commit of top_retire_if becomes one RVFI-style record and Spike steps
// with it: the PC, the register written and the data access of every retired instruction, the
// exceptions, and the interrupts, which Spike takes only when the core does.
//
// Memory map of Spike, as the core sees it:
//   Boot ROM, I-TCM, D-TCM   modeled by Spike, from the same images as the DUT: loads are compared
//   L2                       shared with the DMA: the load data comes from the DUT (the memory
//                            scoreboard checks it against its shadow)
//   control window           peripherals: the load data comes from the DUT (MMIO reads forced)
// A data access the core sends to the Boot ROM or the I-TCM faults (no data path); the record tells
// Spike, which would otherwise read them. mtval is volatile (this core reads it as zero), as in
// scripts/utils/cmp_trace.py.
//
// Reset-aware: if rst_ni drops mid-run (SYS-10), Spike is recreated at BOOT_ROM_BASE using the
// live Boot ROM, I-TCM and D-TCM SRAM contents (which persist across reset in prim_ram_1p).
class top_cosim extends uvm_component;

  top_env_cfg      cfg;
  chandle          h;
  longint unsigned order;
  int unsigned     records, traps, interrupts, errors, resets;
  bit              next_intr;      // the next commit is the first of a handler
  bit              need_reinit;

  localparam int unsigned MaxErrors = 10;

  `uvm_component_utils(top_cosim)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void create_hart();
    if (h != null) spike_cosim_destroy(h);
    h = spike_cosim_create("rv32i_zicsr", "M", 64'(soc_pkg::BOOT_ROM_BASE),
                           "wfi_as_nop=1 check_next_pc=0 trace=spike_commits.log");
    if (h == null) `uvm_fatal("COSIM", "Spike could not be created")
    void'(spike_cosim_add_region(h, "rom", soc_pkg::BOOT_ROM_BASE, soc_pkg::BOOT_ROM_SIZE, 1'b0));
    void'(spike_cosim_add_region(h, "itcm", soc_pkg::ITCM_BASE, soc_pkg::ITCM_SIZE, 1'b0));
    void'(spike_cosim_add_region(h, "dtcm", soc_pkg::DTCM_BASE, soc_pkg::DTCM_SIZE, 1'b0));
    void'(spike_cosim_add_region(h, "l2", soc_pkg::L2_BASE, soc_pkg::L2_SIZE, 1'b1));
    void'(spike_cosim_add_region(h, "ctrl", soc_pkg::CTRL_BASE, soc_pkg::CTRL_SIZE, 1'b1));
    spike_cosim_add_volatile_csr(h, 'h343);   // mtval
    for (int i = 0; i < BootRomWords; i++) write_word(soc_pkg::BOOT_ROM_BASE + 4 * i, BootRomData[i]);
    foreach (cfg.itcm.mem[i]) write_word(cfg.itcm.base + 4 * i, cfg.itcm.mem[i]);
  endfunction

  // Called by the test once the images are in the DUT.
  function void images_loaded();
    create_hart();
    foreach (cfg.dtcm.mem[i]) write_word(cfg.dtcm.base + 4 * i, cfg.dtcm.mem[i]);
    next_intr   = 1'b0;
    need_reinit = 1'b0;
  endfunction

  // Recreate Spike after an asynchronous mid-run reset with the live D-TCM SRAM contents.
  function void reinit_after_reset();
    create_hart();
    for (int unsigned i = 0; i < cfg.dtcm.words; i++) begin
      logic [31:0] w = cfg.bd_vif.dtcm_read(i);
      for (int b = 0; b < 4; b++) begin
        if (!$isunknown(w[8 * b +: 8])) begin
          void'(spike_cosim_write_mem_byte(h, cfg.dtcm.base + 4 * i + b, w[8 * b +: 8]));
        end
      end
    end
    next_intr   = 1'b0;
    need_reinit = 1'b0;
    resets++;
    `uvm_info("COSIM", $sformatf("Spike recreated at reset vector after mid-run reset #%0d", resets),
              UVM_LOW)
  endfunction

  function void write_word(bit [31:0] a, bit [31:0] w);
    for (int b = 0; b < 4; b++) begin
      if (!spike_cosim_write_mem_byte(h, a + b, w[8 * b +: 8])) begin
        `uvm_fatal("COSIM", $sformatf("Spike has no memory at 0x%08h", a + b))
      end
    end
  endfunction

  // The instruction at pc: the Boot ROM, or the program in the I-TCM, which nothing writes. Spike
  // decodes it (a read of a volatile CSR takes the DUT's value) and checks it against its memory.
  function bit [31:0] insn_at(bit [31:0] pc);
    if (pc < soc_pkg::BOOT_ROM_SIZE) return (pc[11:2] < BootRomWords) ? BootRomData[pc[11:2]] : 32'h0;
    if (cfg.itcm.contains(pc)) return cfg.itcm.read_word(pc);
    return 32'h0;
  endfunction

  function void report_errors(string what);
    string msgs[$];
    collect_errors(h, msgs);
    foreach (msgs[i]) `uvm_error("COSIM", $sformatf("%s: %s", what, msgs[i]))
    if (++errors >= MaxErrors) `uvm_fatal("COSIM", "too many mismatches, the core and Spike diverged")
  endfunction

  task run_phase(uvm_phase phase);
    virtual top_retire_if vif = cfg.retire_vif;
    bit [3:0] rmask, wmask;
    forever begin
      @(vif.cb);
      if (h == null) continue;
      if (vif.cb.rst_ni !== 1'b1) begin
        if (records > 0) need_reinit = 1'b1;
        next_intr = 1'b0;
        continue;
      end
      if (need_reinit) reinit_after_reset();

      if (vif.cb.ret_valid) begin
        rmask = (vif.cb.ret_mem && !vif.cb.ret_mem_we) ? vif.cb.ret_mem_be : 4'h0;
        wmask = (vif.cb.ret_mem &&  vif.cb.ret_mem_we) ? vif.cb.ret_mem_be : 4'h0;
        records++;
        if (!step_rvfi(h, order++, insn_at(vif.cb.ret_pc), 1'b0, next_intr, 2'd3, vif.cb.ret_pc, 32'h0,
                       vif.cb.ret_rd, vif.cb.ret_rd_data, vif.cb.ret_mem_addr, rmask, wmask,
                       vif.cb.ret_mem_rdata, vif.cb.ret_mem_wdata)) begin
          report_errors($sformatf("commit of 0x%08h", vif.cb.ret_pc));
        end
        next_intr = 1'b0;
      end

      if (vif.cb.trap_valid) begin
        records++;
        traps++;
        if (!step_rvfi(h, order++, insn_at(vif.cb.trap_pc), 1'b1, next_intr, 2'd3, vif.cb.trap_pc, 32'h0, 5'd0,
                       32'h0, 32'h0, 4'h0, 4'h0, 32'h0, 32'h0, vif.cb.trap_fetch_fault,
                       vif.cb.trap_mem_fault)) begin
          report_errors($sformatf("exception at 0x%08h", vif.cb.trap_pc));
        end
        next_intr = 1'b1;
      end

      if (vif.cb.irq_take) begin
        interrupts++;
        spike_cosim_set_irq_lines(h, 64'(vif.cb.irq_mip));
        next_intr = 1'b1;
      end
    end
  endtask

  function void report_phase(uvm_phase phase);
    if (h == null) return;
    `uvm_info("COSIM", $sformatf({"Spike in lock-step: %0d commits, %0d retired, %0d exceptions, ",
                                  "%0d interrupts, %0d mid-run resets"},
                                 records, spike_cosim_retired_count(h), traps, interrupts, resets),
              UVM_LOW)
  endfunction

endclass
