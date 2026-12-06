// UVM testbench top for rv32_core: clock, reset, the core with its RVFI port, and one interface per
// agent. The core boots at the start of the RAM, as the programs of sw/ are linked.

module tb_core;

  import uvm_pkg::*;
  import core_test_pkg::*;
  `include "uvm_macros.svh"

  localparam logic [31:0] BootAddr = 32'h8000_0000;

  logic clk   = 1'b0;
  logic rst_n = 1'b0;

  always #5ns clk = ~clk;

  initial begin
    repeat (4) @(negedge clk);
    rst_n = 1'b1;
  end

  ibus_if ibus_if_i (.clk_i(clk), .rst_ni(rst_n));
  obi_if  obi_if_i  (.clk_i(clk), .rst_ni(rst_n));
  irq_if  irq_if_i  (.clk_i(clk), .rst_ni(rst_n));
  rvfi_if rvfi_if_i (.clk_i(clk), .rst_ni(rst_n));

  rv32_core #(
    .BootAddr(BootAddr)
  ) dut (
    .clk_i               (clk),
    .rst_ni              (rst_n),
    .instr_req_o         (ibus_if_i.req),
    .instr_addr_o        (ibus_if_i.addr),
    .instr_rdata_i       (ibus_if_i.rdata),
    .instr_err_i         (ibus_if_i.err),
    .data_req_o          (obi_if_i.req),
    .data_gnt_i          (obi_if_i.gnt),
    .data_addr_o         (obi_if_i.addr),
    .data_we_o           (obi_if_i.we),
    .data_be_o           (obi_if_i.be),
    .data_wdata_o        (obi_if_i.wdata),
    .data_rvalid_i       (obi_if_i.rvalid),
    .data_rdata_i        (obi_if_i.rdata),
    .data_err_i          (obi_if_i.err),
    .irq_timer_i         (irq_if_i.irq_timer),
    .irq_external_i      (irq_if_i.irq_external),
    .rvfi_valid          (rvfi_if_i.valid),
    .rvfi_order          (rvfi_if_i.order),
    .rvfi_insn           (rvfi_if_i.insn),
    .rvfi_trap           (rvfi_if_i.trap),
    .rvfi_halt           (rvfi_if_i.halt),
    .rvfi_intr           (rvfi_if_i.intr),
    .rvfi_mode           (rvfi_if_i.mode),
    .rvfi_ixl            (rvfi_if_i.ixl),
    .rvfi_rd_addr        (rvfi_if_i.rd_addr),
    .rvfi_rd_wdata       (rvfi_if_i.rd_wdata),
    .rvfi_pc_rdata       (rvfi_if_i.pc_rdata),
    .rvfi_pc_wdata       (rvfi_if_i.pc_wdata),
    .rvfi_mem_addr       (rvfi_if_i.mem_addr),
    .rvfi_mem_rmask      (rvfi_if_i.mem_rmask),
    .rvfi_mem_wmask      (rvfi_if_i.mem_wmask),
    .rvfi_mem_rdata      (rvfi_if_i.mem_rdata),
    .rvfi_mem_wdata      (rvfi_if_i.mem_wdata),
    .rvfi_ext_mip        (rvfi_if_i.ext_mip),
    .rvfi_ext_fetch_fault(rvfi_if_i.ext_fetch_fault),
    .rvfi_ext_mem_fault  (rvfi_if_i.ext_mem_fault)
  );

  initial begin
    uvm_config_db #(virtual ibus_if)::set(null, "uvm_test_top", "ibus_vif", ibus_if_i);
    uvm_config_db #(virtual obi_if)::set(null, "uvm_test_top", "obi_vif", obi_if_i);
    uvm_config_db #(virtual irq_if)::set(null, "uvm_test_top", "irq_vif", irq_if_i);
    uvm_config_db #(virtual rvfi_if)::set(null, "uvm_test_top", "rvfi_vif", rvfi_if_i);
    run_test();
  end

  // UVM ends with exit status 0 even after UVM_ERROR or UVM_FATAL: turn them into a simulator
  // error, so the run fails (verif/README.md). The counts are read here, not in declarations,
  // which would run once at time 0.
  final begin : exit_status
    uvm_report_server server;
    int unsigned      errors;
    server = uvm_report_server::get_server();
    errors = server.get_severity_count(UVM_ERROR) + server.get_severity_count(UVM_FATAL);
    if (errors != 0) $error("%0d UVM_ERROR or UVM_FATAL reports", errors);
  end

endmodule
