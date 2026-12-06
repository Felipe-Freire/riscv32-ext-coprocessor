// Everything around the program, for the whole run: how the data memory answers (delays, error
// responses) and, optionally, random interrupts. It never ends by itself; the test stops it when
// the program writes tohost. The instructions come from the program, not from here.

class core_traffic_vseq extends core_base_vseq;

  // Data port (obi_rsp_seq)
  int unsigned gnt_max      = 0;
  int unsigned rsp_max      = 0;
  int unsigned zero_pct     = 50;
  int unsigned err_permille = 0;

  // Interrupts (irq_rand_seq)
  bit          irq_on        = 0;
  int unsigned irq_min_delay = 20;
  int unsigned irq_max_delay = 300;
  int unsigned irq_pulse_pct = 20;

  `uvm_object_utils(core_traffic_vseq)

  function new(string name = "core_traffic_vseq");
    super.new(name);
  endfunction

  task body();
    obi_rsp_seq  mem_seq = obi_rsp_seq::type_id::create("mem_seq");
    irq_rand_seq irq_seq = irq_rand_seq::type_id::create("irq_seq");
    mem_seq.gnt_max       = gnt_max;
    mem_seq.rsp_max       = rsp_max;
    mem_seq.zero_pct      = zero_pct;
    mem_seq.err_permille  = err_permille;
    irq_seq.min_delay     = irq_min_delay;
    irq_seq.max_delay     = irq_max_delay;
    irq_seq.pulse_pct     = irq_pulse_pct;
    `uvm_info("VSEQ", $sformatf({"data port: grant 0..%0d, response +0..%0d, %0d%% without delay, ",
                                 "%0d errors per 1000; interrupts %s"}, gnt_max, rsp_max,
                                zero_pct, err_permille,
                                irq_on ? $sformatf("every %0d..%0d cycles", irq_min_delay,
                                                   irq_max_delay) : "off"), UVM_LOW)
    fork
      mem_seq.start(p_sequencer.obi_sqr);
      if (irq_on) irq_seq.start(p_sequencer.irq_sqr);
    join
  endtask

endclass
