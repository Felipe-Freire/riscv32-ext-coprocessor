// Turns each valid RVFI cycle into an rvfi_item on the analysis port.

class rvfi_monitor extends uvm_monitor;

  virtual rvfi_if                 vif;
  uvm_analysis_port #(rvfi_item)  ap;

  `uvm_component_utils(rvfi_monitor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  task run_phase(uvm_phase phase);
    longint unsigned cycle = 0;
    forever begin
      @(vif.mon_cb);
      cycle = vif.rst_ni ? cycle + 1 : 0;
      if (vif.rst_ni && vif.mon_cb.valid) begin
        rvfi_item it = rvfi_item::type_id::create("rvfi_item");
        it.order           = vif.mon_cb.order;
        it.insn            = vif.mon_cb.insn;
        it.trap            = vif.mon_cb.trap;
        it.intr            = vif.mon_cb.intr;
        it.mode            = vif.mon_cb.mode;
        it.rd_addr         = vif.mon_cb.rd_addr;
        it.rd_wdata        = vif.mon_cb.rd_wdata;
        it.pc_rdata        = vif.mon_cb.pc_rdata;
        it.pc_wdata        = vif.mon_cb.pc_wdata;
        it.mem_addr        = vif.mon_cb.mem_addr;
        it.mem_rmask       = vif.mon_cb.mem_rmask;
        it.mem_wmask       = vif.mon_cb.mem_wmask;
        it.mem_rdata       = vif.mon_cb.mem_rdata;
        it.mem_wdata       = vif.mon_cb.mem_wdata;
        it.ext_mip         = vif.mon_cb.ext_mip;
        it.ext_fetch_fault = vif.mon_cb.ext_fetch_fault;
        it.ext_mem_fault   = vif.mon_cb.ext_mem_fault;
        it.cycle           = cycle;
        `uvm_info("RVFI", it.convert2string(), UVM_HIGH)
        ap.write(it);
      end
    end
  endtask

endclass
