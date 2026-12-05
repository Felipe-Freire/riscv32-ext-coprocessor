// Watches the program's stores on the data port: the HTIF tohost word, which ends the run with the
// program's exit code, and irq_ack, through which the trap handler of crt0 acknowledges interrupt
// lines (bit 0 timer, bit 1 external). Only accesses that completed without error count.

class core_sw_monitor extends uvm_subscriber #(obi_item);

  core_env_cfg cfg;
  irq_driver   irq_drv;    // null without an interrupt agent

  int unsigned n_acks;

  `uvm_component_utils(core_sw_monitor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void write(obi_item t);
    if (!t.we || t.rsp_err) return;
    if (t.addr == cfg.tohost_addr && t.wdata != 0 && !cfg.tohost_ev.is_on()) begin
      cfg.tohost_value = t.wdata;
      `uvm_info("SW", $sformatf("tohost = 0x%08h: the program exits with code %0d", t.wdata,
                                t.wdata >> 1), UVM_LOW)
      cfg.tohost_ev.trigger();
    end
    if (cfg.has_irq_ack && t.addr == cfg.irq_ack_addr) begin
      n_acks++;
      if (irq_drv != null) irq_drv.ack(t.wdata[1:0]);
    end
  endfunction

endclass
