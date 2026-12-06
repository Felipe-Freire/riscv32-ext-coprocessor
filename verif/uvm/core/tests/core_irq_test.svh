// Random timer and external interrupts while the program runs, with random memory delays. The
// program's crt0 enables both interrupts when irq_enable is set, which this test patches into the
// image, and its handler acknowledges each line through irq_ack. Spike takes each interrupt where
// the core did, so the handler entry, mepc and mcause are all checked. At least one interrupt must
// be taken.
//
// Only for programs that keep crt0's handler: trap and csr install their own.

class core_irq_test extends core_base_test;

  `uvm_component_utils(core_irq_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    if (!cfg.has_irq_ack) `uvm_fatal("CFG", "the program has no irq_ack: it does not use sw/common/crt0.S")
    patch_word("irq_enable", 1);
    vseq.irq_on   = 1;
    vseq.gnt_max  = 2;
    vseq.rsp_max  = 2;
    vseq.zero_pct = 60;
  endfunction

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (env.sb.n_irq_entries == 0) begin
      `uvm_error("TEST", "no interrupt was taken: the program is too short for this test")
    end
  endfunction

endclass
