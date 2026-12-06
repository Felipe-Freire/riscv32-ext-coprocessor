// Drives the interrupt lines from irq_item. Lines change on the rising clock edge (nonblocking),
// as the outputs of a timer or an interrupt controller would. ack() is how the environment tells
// the driver that software acknowledged a line (core_sw_monitor sees the store to irq_ack).

class irq_driver extends uvm_driver #(irq_item);

  irq_agent_cfg cfg;

  protected bit [1:0] acked;

  int unsigned        n_raised[2];

  `uvm_component_utils(irq_driver)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Software acknowledged the lines in mask: they drop at the next clock edge.
  function void ack(bit [1:0] mask);
    acked |= mask;
  endfunction

  task run_phase(uvm_phase phase);
    virtual irq_if vif = cfg.vif;
    vif.irq_timer    <= 1'b0;
    vif.irq_external <= 1'b0;
    @(posedge vif.clk_i iff vif.rst_ni);
    forever begin
      irq_item it;
      seq_item_port.get_next_item(it);
      repeat (it.delay) @(posedge vif.clk_i);
      acked = 2'b00;
      drive(it.lines, 1'b1);
      foreach (n_raised[i]) if (it.lines[i]) n_raised[i]++;
      if (it.until_ack) begin
        // Each line drops at the first clock edge after its own acknowledge: the handler takes
        // one cause at a time, so with both lines raised the other one stays pending.
        bit [1:0] high = it.lines;
        for (int unsigned n = 0; high != 2'b00 && n < cfg.max_hold; n++) begin
          @(posedge vif.clk_i);
          drive(high & acked, 1'b0);
          high &= ~acked;
        end
        drive(high, 1'b0);
      end else begin
        repeat (it.pulse) @(posedge vif.clk_i);
        drive(it.lines, 1'b0);
      end
      @(posedge vif.clk_i);
      seq_item_port.item_done();
    end
  endtask

  protected function void drive(bit [1:0] lines, bit level);
    if (lines[0]) cfg.vif.irq_timer    <= level;
    if (lines[1]) cfg.vif.irq_external <= level;
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("IRQ", $sformatf("raised the timer line %0d times, the external line %0d times",
                               n_raised[0], n_raised[1]), UVM_LOW)
  endfunction

endclass
