// Memory delays and interrupt rates drawn from the seed: run it with SEED=random.

class core_rand_test extends core_irq_test;

  `uvm_component_utils(core_rand_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void configure();
    super.configure();
    vseq.gnt_max       = $urandom_range(5);
    vseq.rsp_max       = $urandom_range(5);
    vseq.zero_pct      = $urandom_range(90);
    // At least 40 cycles between an acknowledge and the next interrupt: the handler takes about 20
    // instructions, and with memory delays a shorter gap would leave the program no time to run.
    vseq.irq_min_delay = $urandom_range(40, 100);
    vseq.irq_max_delay = vseq.irq_min_delay + $urandom_range(20, 400);
    vseq.irq_pulse_pct = $urandom_range(50);
  endfunction

endclass
