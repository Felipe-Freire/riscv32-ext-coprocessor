// Responds to fetches like an I-TCM: on each clock edge with the request high, the word at the
// address (or an access fault) for the next cycle. The core reads the word combinationally in ID,
// so the outputs change with nonblocking assignments, as a memory's output register would.

class ibus_driver extends uvm_component;

  ibus_agent_cfg cfg;

  int unsigned   n_fetches, n_errors;

  `uvm_component_utils(ibus_driver)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    virtual ibus_if vif = cfg.vif;
    vif.rdata <= '0;
    vif.err   <= 1'b0;
    forever begin
      @(posedge vif.clk_i);
      if (vif.rst_ni && vif.req) begin
        bit [31:0] addr = vif.addr;
        bit        err;
        err = !cfg.mem.in_range(addr) ||
              (cfg.err_permille != 0 && cfg.err_allowed(addr) &&
               $urandom_range(999) < cfg.err_permille);
        vif.rdata <= err ? 32'h0 : cfg.mem.read_word(addr);
        vif.err   <= err;
        n_fetches++;
        if (err && cfg.mem.in_range(addr)) n_errors++;
      end
    end
  endtask

  function void report_phase(uvm_phase phase);
    `uvm_info("IBUS", $sformatf("%0d fetches, %0d injected access faults", n_fetches, n_errors),
              UVM_LOW)
  endfunction

endclass
