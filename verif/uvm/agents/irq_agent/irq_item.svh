// One interrupt request: after `delay` cycles, raise `lines`, then either hold them until software
// acknowledges them (irq_driver::ack) or drop them again after `pulse` cycles. A pulse that ends
// before the core takes it tests an interrupt that goes away while pending.

class irq_item extends uvm_sequence_item;

  rand bit [1:0]    lines;       // bit 0 timer (MTIP), bit 1 external (MEIP)
  rand int unsigned delay;
  rand bit          until_ack;
  rand int unsigned pulse;

  constraint c_lines   { lines != 2'b00; }
  constraint c_default { soft delay inside {[20:300]}; soft until_ack == 1'b1;
                         soft pulse inside {[1:20]}; }

  `uvm_object_utils_begin(irq_item)
    `uvm_field_int(lines,     UVM_ALL_ON | UVM_BIN)
    `uvm_field_int(delay,     UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(until_ack, UVM_ALL_ON)
    `uvm_field_int(pulse,     UVM_ALL_ON | UVM_DEC)
  `uvm_object_utils_end

  function new(string name = "irq_item");
    super.new(name);
  endfunction

endclass
