// Random access faults on both ports: instruction fetches and data accesses answered with an
// error. Each one traps, crt0's handler retries the instruction, and the program must still exit
// with code 0. Spike is told about every fault through RVFI, so the traps are checked too. Fetches
// of crt0's own code are never faulted: before it sets mtvec there is no handler, and a fault
// inside the handler would overwrite the mepc it must return to.
//
// Only for programs that keep crt0's handler: trap and csr install their own.

class core_buserr_test extends core_base_test;

  `uvm_component_utils(core_buserr_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    vseq.err_permille     = 30;
    vseq.gnt_max          = 2;
    vseq.rsp_max          = 2;
    cfg.ibus_cfg.err_permille = 10;
    // crt0's code: the two instructions before mtvec is set, and the handler itself
    cfg.ibus_cfg.no_err_lo.push_back(cfg.symbol("_start"));
    cfg.ibus_cfg.no_err_hi.push_back(cfg.symbol("trap_default_end"));
  endfunction

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (env.sb.n_fetch_faults == 0 || env.sb.n_mem_faults == 0) begin
      `uvm_error("TEST", $sformatf({"%0d fetch faults and %0d data faults were taken: the program ",
                                    "is too short to exercise both"}, env.sb.n_fetch_faults,
                                   env.sb.n_mem_faults))
    end
  endfunction

endclass
