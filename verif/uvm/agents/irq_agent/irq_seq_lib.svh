// Interrupt sequences.

// Random interrupts, one after the other, until stopped: either line or both, mostly held until
// software acknowledges them, sometimes a short pulse that may vanish before the core takes it.
class irq_rand_seq extends uvm_sequence #(irq_item);

  int unsigned min_delay = 20;
  int unsigned max_delay = 300;
  int unsigned pulse_pct = 20;    // share of pulses, in percent
  int unsigned count     = 0;     // 0: forever

  `uvm_object_utils(irq_rand_seq)

  function new(string name = "irq_rand_seq");
    super.new(name);
  endfunction

  task body();
    for (int unsigned n = 0; count == 0 || n < count; n++) begin
      irq_item it = irq_item::type_id::create("it");
      start_item(it);
      // Soft defaults clamp delay to [20:300] and override dist to force until_ack == 1.
      it.c_default.constraint_mode(0);
      if (!it.randomize() with {
            delay     inside {[min_delay:max_delay]};
            until_ack dist {1'b1 := 100 - pulse_pct, 1'b0 := pulse_pct};
            pulse     inside {[1:20]};
          }) begin
        `uvm_fatal("SEQ", "irq_item randomization failed")
      end
      finish_item(it);
    end
  endtask

endclass
