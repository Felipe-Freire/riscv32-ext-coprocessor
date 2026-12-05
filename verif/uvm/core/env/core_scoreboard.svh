// Lock-step comparison against Spike (verif/models/riscv): every RVFI record is replayed on the
// reference, which checks the PC, the instruction word, the next PC, the register write, the data
// access (address, byte mask, load and store data) and the trap decision.
//
// Spike runs the same image from the same memory map: one modeled region over mem_model, filled
// from it before the run. Accesses outside it fault on both sides. Bus errors the agents inject
// reach Spike through rvfi_ext_fetch_fault / rvfi_ext_mem_fault, and the interrupt lines through
// rvfi_ext_mip, set before each record so Spike takes an interrupt exactly where the core did
// (when a record has rvfi_intr and the one before it was no trap).
//
// Where the core legitimately differs from Spike, Spike is told so:
//   * mtval reads as zero (allowed by the privileged spec): a constant 0;
//   * mvendorid, marchid, mimpid read as zero, Spike's marchid is 5: constants;
//   * WARL fields the core does not implement: mtvec has no vectored mode, mie only MTIE and MEIE,
//     mcause a 4-bit code, mstatus only MIE, MPIE and MPP (always M);
//   * minstret and minstreth join the counters whose reads take the core's value.

class core_scoreboard extends uvm_subscriber #(rvfi_item);

  core_env_cfg     cfg;
  chandle          ref_h;

  int unsigned     n_records, n_retired, n_traps, n_irq_entries, n_fetch_faults, n_mem_faults;
  int unsigned     n_mismatches;
  rvfi_item        last;

  localparam int CsrMstatus = 'h300, CsrMie = 'h304, CsrMtvec = 'h305, CsrMcause = 'h342,
                 CsrMtval = 'h343, CsrMvendorid = 'hF11, CsrMarchid = 'hF12, CsrMimpid = 'hF13,
                 CsrMinstret = 'hB02, CsrMinstreth = 'hB82;

  `uvm_component_utils(core_scoreboard)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void start_of_simulation_phase(uvm_phase phase);
    string options = "wfi_as_nop=1";   // the core decodes WFI as a no-op
    int unsigned n_bytes = 0;

    if (cfg.spike_trace != "") options = {options, " trace=", cfg.spike_trace};
    ref_h = spike_cosim_create(cfg.spike_isa, "M", cfg.boot_addr, options);
    if (ref_h == null) `uvm_fatal("SPIKE", "spike_cosim_create failed, see the log above")
    if (spike_cosim_add_region(ref_h, "ram", cfg.mem.base, cfg.mem.size, 1'b0) == 0) begin
      `uvm_fatal("SPIKE", "spike_cosim_add_region failed")
    end
    foreach (cfg.mem.words[i]) begin
      for (int b = 0; b < 4; b++) begin
        void'(spike_cosim_write_mem_byte(ref_h, longint'(cfg.mem.base) + 4 * longint'(i) + b,
                                         cfg.mem.words[i][8*b +: 8]));
      end
      n_bytes += 4;
    end

    spike_cosim_set_csr_constant(ref_h, CsrMtval, 0);
    spike_cosim_set_csr_constant(ref_h, CsrMvendorid, 0);
    spike_cosim_set_csr_constant(ref_h, CsrMarchid, 0);
    spike_cosim_set_csr_constant(ref_h, CsrMimpid, 0);
    spike_cosim_set_csr_warl_mask(ref_h, CsrMtvec, ~64'h3, 0);
    spike_cosim_set_csr_warl_mask(ref_h, CsrMie, 64'h880, 0);
    spike_cosim_set_csr_warl_mask(ref_h, CsrMcause, 64'h8000_000F, 0);
    spike_cosim_set_csr_warl_mask(ref_h, CsrMstatus, 64'h1888, 0);
    spike_cosim_add_volatile_csr(ref_h, CsrMinstret);
    spike_cosim_add_volatile_csr(ref_h, CsrMinstreth);

    `uvm_info("SPIKE", $sformatf("Spike (%s, M mode) at 0x%08h, %0d bytes of image", cfg.spike_isa,
                                 cfg.boot_addr, n_bytes), UVM_LOW)
  endfunction

  function void write(rvfi_item t);
    string msgs[$];
    bit    ok;

    n_records++;
    if (t.trap)                   n_traps++;
    else                          n_retired++;
    if (t.intr && (last == null || !last.trap)) n_irq_entries++;
    if (t.ext_fetch_fault)        n_fetch_faults++;
    if (t.ext_mem_fault)          n_mem_faults++;
    last = t;

    spike_cosim_set_irq_lines(ref_h, t.ext_mip);
    ok = step_rvfi(ref_h, t.order, t.insn, t.trap, t.intr, t.mode, t.pc_rdata, t.pc_wdata,
                   t.rd_addr, t.rd_wdata, t.mem_addr, t.mem_rmask, t.mem_wmask, t.mem_rdata,
                   t.mem_wdata, t.ext_fetch_fault, t.ext_mem_fault);
    if (!ok) begin
      collect_errors(ref_h, msgs);
      n_mismatches++;
      `uvm_error("SPIKE", $sformatf("core %s", t.convert2string()))
      foreach (msgs[i]) `uvm_error("SPIKE", msgs[i])
      if (n_mismatches >= cfg.max_errors) begin
        `uvm_fatal("SPIKE", $sformatf("%0d mismatches against Spike, stopping", n_mismatches))
      end
    end
  endfunction

  function void check_phase(uvm_phase phase);
    if (n_records == 0) `uvm_error("SPIKE", "no instruction retired")
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("SPIKE", $sformatf({"%0d records compared with Spike: %0d retired, %0d traps ",
                                  "(%0d fetch faults, %0d data faults), %0d interrupts taken, ",
                                  "%0d mismatches"}, n_records, n_retired, n_traps,
                                 n_fetch_faults, n_mem_faults, n_irq_entries, n_mismatches),
              UVM_LOW)
  endfunction

  function void final_phase(uvm_phase phase);
    if (ref_h != null) spike_cosim_destroy(ref_h);
    ref_h = null;
  endfunction

endclass
