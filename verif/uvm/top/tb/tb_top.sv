// Testbench of soc_top (verif/uvm/top/README.md). The DUT runs a program from sw/tests, loaded
// through the backdoor before reset; the UVM environment watches it through passive interfaces on
// its internal ports and checks the data flow:
//
//   fetch            top_fetch_if   core fetch port (after the Boot ROM / I-TCM demux)
//   core_obi         obi_if         core data port
//   dtcm_obi         obi_if         D-TCM port of the demux
//   core_axi         axi_if         core bridge -> data crossbar (master 0)
//   dma_axi          axi_if         DMA -> data crossbar (master 1)
//   l2_axi[0..1]     axi_if         crossbar -> L2 banks
//   periph[0..3]     axil_if        control crossbar -> timer, DMA, coprocessor, GPIO
//   a_if, b_if, c_if axis_if        DMA <-> coprocessor streams
//   irq              top_irq_if     interrupt lines and the core's enables
//   retire           top_retire_if  commits of the core, for the co-simulation
//
// The interfaces are assigned from inside the DUT, so at gate level (GLS) only the pins remain:
// clocks, reset and the GPIO, through which every test ends. gpio_i is gpio_o inverted
// (rtl/top/README.md#test-protocol) unless the test drives it.
module tb_top;
  import uvm_pkg::*;
  import soc_pkg::*;
  import top_test_pkg::*;

  top_tb_if    tb_if ();
  top_bd_if    bd_if ();
  coproc_tb_if cop_tb_if ();

  // ---- Clocks and reset ---------------------------------------------------------------------------

  initial begin : gen_clk
    wait (tb_if.clocks_on);
    forever #(tb_if.sys_period / 2) tb_if.clk = ~tb_if.clk;
  end

  initial begin : gen_clk_acc
    wait (tb_if.clocks_on);
    #(tb_if.acc_phase);
    forever #(tb_if.acc_period / 2) tb_if.clk_acc = ~tb_if.clk_acc;
  end

  // Inputs change InDelay after the edge, as the input delay of the constraints assumes.
  localparam time InDelay = 1ns;

  logic        rst_n_d;
  logic [31:0] gpio_i_d;

  assign tb_if.gpio_i = tb_if.gpio_drive ? tb_if.gpio_value : ~tb_if.gpio_o;
  assign #InDelay rst_n_d  = tb_if.rst_n;
  assign #InDelay gpio_i_d = tb_if.gpio_i;

  soc_top dut (
    .clk_i    (tb_if.clk    ),
    .rst_ni   (rst_n_d      ),
    .clk_acc_i(tb_if.clk_acc),
    .gpio_i   (gpio_i_d     ),
    .gpio_o   (tb_if.gpio_o )
  );

  // The coprocessor scoreboard of verif/uvm/coproc, reused here, reads the reset and the clock
  // periods from its own interface.
  always @(tb_if.rst_n) cop_tb_if.rst_n = tb_if.rst_n;
  always @(tb_if.sys_period or tb_if.acc_period) begin
    cop_tb_if.sys_period = tb_if.sys_period;
    cop_tb_if.acc_period = tb_if.acc_period;
  end

  // ---- Interfaces on the internal ports -------------------------------------------------------

  // The interfaces follow the reset of the DUT as prim_rst_sync releases it, two edges after rst_ni.
  logic clk, rst_n;

  assign clk = tb_if.clk;
`ifndef GLS
  assign rst_n = dut.rst_n;
`else
  assign rst_n = tb_if.rst_n;
`endif

  top_fetch_if  fetch  (.clk_i(clk), .rst_ni(rst_n));
  obi_if        core_obi (.clk_i(clk), .rst_ni(rst_n));
  obi_if        dtcm_obi (.clk_i(clk), .rst_ni(rst_n));
  axi_if        core_axi (.clk_i(clk), .rst_ni(rst_n));
  axi_if        dma_axi  (.clk_i(clk), .rst_ni(rst_n));
  axi_if        l2_axi[DATA_NUM_SLV] (.clk_i(clk), .rst_ni(rst_n));
  axil_if       periph[CTRL_NUM_SLV] (.clk_i(clk), .rst_ni(rst_n));
  axis_if       a_if   (.clk_i(clk), .rst_ni(rst_n));
  axis_if       b_if   (.clk_i(clk), .rst_ni(rst_n));
  axis_if       c_if   (.clk_i(clk), .rst_ni(rst_n));
  top_irq_if    irq    (.clk_i(clk), .rst_ni(rst_n));
  top_retire_if retire (.clk_i(clk), .rst_ni(rst_n));

`ifndef GLS

`define TOP_OBI(IF, REQ, RSP) \
  assign IF.req    = REQ.req;    \
  assign IF.gnt    = RSP.gnt;    \
  assign IF.addr   = REQ.addr;   \
  assign IF.we     = REQ.we;     \
  assign IF.be     = REQ.be;     \
  assign IF.wdata  = REQ.wdata;  \
  assign IF.rvalid = RSP.rvalid; \
  assign IF.rdata  = RSP.rdata;  \
  assign IF.err    = RSP.err;

`define TOP_AXI(IF, REQ, RSP) \
  assign IF.aw_id    = 8'(REQ.aw.id);    \
  assign IF.aw_addr  = REQ.aw.addr;      \
  assign IF.aw_len   = REQ.aw.len;       \
  assign IF.aw_size  = REQ.aw.size;      \
  assign IF.aw_burst = REQ.aw.burst;     \
  assign IF.aw_valid = REQ.aw_valid;     \
  assign IF.aw_ready = RSP.aw_ready;     \
  assign IF.w_data   = REQ.w.data;       \
  assign IF.w_strb   = REQ.w.strb;       \
  assign IF.w_last   = REQ.w.last;       \
  assign IF.w_valid  = REQ.w_valid;      \
  assign IF.w_ready  = RSP.w_ready;      \
  assign IF.b_id     = 8'(RSP.b.id);     \
  assign IF.b_resp   = RSP.b.resp;       \
  assign IF.b_valid  = RSP.b_valid;      \
  assign IF.b_ready  = REQ.b_ready;      \
  assign IF.ar_id    = 8'(REQ.ar.id);    \
  assign IF.ar_addr  = REQ.ar.addr;      \
  assign IF.ar_len   = REQ.ar.len;       \
  assign IF.ar_size  = REQ.ar.size;      \
  assign IF.ar_burst = REQ.ar.burst;     \
  assign IF.ar_valid = REQ.ar_valid;     \
  assign IF.ar_ready = RSP.ar_ready;     \
  assign IF.r_id     = 8'(RSP.r.id);     \
  assign IF.r_data   = RSP.r.data;       \
  assign IF.r_resp   = RSP.r.resp;       \
  assign IF.r_last   = RSP.r.last;       \
  assign IF.r_valid  = RSP.r_valid;      \
  assign IF.r_ready  = REQ.r_ready;

`define TOP_AXIL(IF, REQ, RSP) \
  assign IF.awaddr  = REQ.aw.addr;  \
  assign IF.awvalid = REQ.aw_valid; \
  assign IF.awready = RSP.aw_ready; \
  assign IF.wdata   = REQ.w.data;   \
  assign IF.wstrb   = REQ.w.strb;   \
  assign IF.wvalid  = REQ.w_valid;  \
  assign IF.wready  = RSP.w_ready;  \
  assign IF.bresp   = RSP.b.resp;   \
  assign IF.bvalid  = RSP.b_valid;  \
  assign IF.bready  = REQ.b_ready;  \
  assign IF.araddr  = REQ.ar.addr;  \
  assign IF.arvalid = REQ.ar_valid; \
  assign IF.arready = RSP.ar_ready; \
  assign IF.rdata   = RSP.r.data;   \
  assign IF.rresp   = RSP.r.resp;   \
  assign IF.rvalid  = RSP.r_valid;  \
  assign IF.rready  = REQ.r_ready;

  assign fetch.req   = dut.instr_req;
  assign fetch.addr  = dut.instr_addr;
  assign fetch.rdata = dut.instr_rdata;
  assign fetch.err   = dut.instr_err;

  `TOP_OBI(core_obi, dut.core_req, dut.core_rsp)
  `TOP_OBI(dtcm_obi, dut.dtcm_req, dut.dtcm_rsp)
  `TOP_AXI(core_axi, dut.u_bus.data_req[DATA_MST_CORE], dut.u_bus.data_rsp[DATA_MST_CORE])
  `TOP_AXI(dma_axi, dut.dma_req, dut.dma_rsp)
  for (genvar b = 0; b < DATA_NUM_SLV; b++) begin : gen_l2_if
    `TOP_AXI(l2_axi[b], dut.l2_req[b], dut.l2_rsp[b])
  end
  for (genvar p = 0; p < CTRL_NUM_SLV; p++) begin : gen_periph_if
    `TOP_AXIL(periph[p], dut.periph_req[p], dut.periph_rsp[p])
  end

  assign a_if.tdata  = 256'(dut.a_tdata);
  assign a_if.tvalid = dut.a_tvalid;
  assign a_if.tready = dut.a_tready;
  assign b_if.tdata  = 256'(dut.b_tdata);
  assign b_if.tvalid = dut.b_tvalid;
  assign b_if.tready = dut.b_tready;
  assign c_if.tdata  = 256'(dut.c_tdata);
  assign c_if.tvalid = dut.c_tvalid;
  assign c_if.tready = dut.c_tready;

  // Interrupts, at the core.
  assign irq.irq_timer     = dut.irq_timer;
  assign irq.irq_external  = dut.irq_external;
  assign irq.mie           = dut.u_core.u_mem_stage.u_csr.mie_q;
  assign irq.mtie          = dut.u_core.u_mem_stage.u_csr.mtie_q;
  assign irq.meie          = dut.u_core.u_mem_stage.u_csr.meie_q;
  assign irq.irq_take      = dut.u_core.u_mem_stage.u_csr.irq_take;
  assign irq.take_external = dut.u_core.u_mem_stage.u_csr.irq_external;
  assign irq.blocked       = !dut.u_core.u_mem_stage.u_csr.irq_allowed_i;
  assign irq.mret_take     = dut.u_core.u_mem_stage.u_csr.mret_take;

  // Internal RTL observability for end-of-test checks, RAL BUSY protection and mid-job reset.
  assign tb_if.cop_busy    = dut.u_coproc.u_regs.busy_q || dut.u_coproc.core_busy;
  assign tb_if.cop_a_empty = !dut.u_coproc.a_tvalid_acc;
  assign tb_if.cop_b_empty = !dut.u_coproc.b_tvalid_acc;
  assign tb_if.cop_c_empty = !dut.u_coproc.c_tvalid_o;
  assign tb_if.dma_busy    = dut.u_dma.u_regs.busy_q;

  // Commits of the core. An instruction leaves MEM for WB on an edge without freeze; what its
  // record needs from MEM is registered then, as memwb_* is. Its data request was granted in EX,
  // before it reached MEM, so the request is registered at its grant.
  logic        req_we;
  logic [31:0] req_addr, req_wdata;
  logic [3:0]  req_be;
  logic [31:0] wb_pc, wb_mem_addr, wb_mem_wdata, wb_mem_rdata;
  logic [3:0]  wb_mem_be;
  logic        wb_mem, wb_mem_we;

  always_ff @(posedge clk) begin : core_req_reg
    if (dut.u_core.data_req_o && dut.u_core.data_gnt_i) begin
      req_we    <= dut.u_core.data_we_o;
      req_addr  <= {dut.u_core.data_addr_o[31:2], 2'b00};
      req_be    <= dut.u_core.data_be_o;
      req_wdata <= dut.u_core.data_wdata_o;
    end
  end

  always_ff @(posedge clk) begin : core_wb_reg
    if (!dut.u_core.freeze) begin
      wb_pc        <= {dut.u_core.exmem.pc, 2'b00};
      wb_mem       <= dut.u_core.exmem.req;
      wb_mem_we    <= req_we;
      wb_mem_addr  <= req_addr;
      wb_mem_be    <= req_be;
      wb_mem_wdata <= req_wdata;
      wb_mem_rdata <= dut.u_core.u_mem_stage.rsp_data;
    end
  end

  assign retire.ret_valid     = dut.u_core.memwb_valid && !dut.u_core.freeze;
  assign retire.ret_pc        = wb_pc;
  assign retire.ret_rd        = dut.u_core.memwb_rd_we ? dut.u_core.memwb_rd : 5'd0;
  assign retire.ret_rd_data   = dut.u_core.memwb_data;
  assign retire.ret_mem       = wb_mem;
  assign retire.ret_mem_we    = wb_mem_we;
  assign retire.ret_mem_addr  = wb_mem_addr;
  assign retire.ret_mem_be    = wb_mem_be;
  assign retire.ret_mem_wdata = wb_mem_wdata;
  assign retire.ret_mem_rdata = wb_mem_rdata;

  assign retire.trap_valid       = dut.u_core.u_mem_stage.u_csr.exc_take;
  assign retire.trap_pc          = {dut.u_core.exmem.pc, 2'b00};
  assign retire.trap_fetch_fault = dut.u_core.exmem.exc &&
                                   dut.u_core.exmem.exc_cause == rv32_pkg::EXC_INSTR_ACCESS_FAULT;
  assign retire.trap_mem_fault   = dut.u_core.u_mem_stage.access_fault;

  assign retire.irq_take = dut.u_core.u_mem_stage.u_csr.irq_take;
  assign retire.irq_mip  = {20'h0, dut.u_core.u_mem_stage.u_csr.meip_q, 3'b000,
                            dut.u_core.u_mem_stage.u_csr.mtip_q, 7'b0};

  `undef TOP_OBI
  `undef TOP_AXI
  `undef TOP_AXIL

`else

  // Nothing drives the internal interfaces at gate level: their protocol assertions are off.
  assign tb_if.cop_busy    = 1'b0;
  assign tb_if.cop_a_empty = 1'b1;
  assign tb_if.cop_b_empty = 1'b1;
  assign tb_if.cop_c_empty = 1'b1;
  assign tb_if.dma_busy    = 3'b000;
  initial $assertoff(0, fetch, core_obi, dtcm_obi, core_axi, dma_axi, l2_axi[0], l2_axi[1],
                     periph[0], periph[1], periph[2], periph[3], a_if, b_if, c_if, irq);

`endif

  // ---- UVM --------------------------------------------------------------------------------------

  initial begin
    uvm_config_db #(virtual top_tb_if)::set(null, "uvm_test_top", "tb_vif", tb_if);
    uvm_config_db #(virtual top_bd_if)::set(null, "uvm_test_top", "bd_vif", bd_if);
    uvm_config_db #(virtual coproc_tb_if)::set(null, "uvm_test_top", "cop_tb_vif", cop_tb_if);
    uvm_config_db #(virtual top_fetch_if)::set(null, "uvm_test_top", "fetch_vif", fetch);
    uvm_config_db #(virtual obi_if)::set(null, "uvm_test_top", "core_obi_vif", core_obi);
    uvm_config_db #(virtual obi_if)::set(null, "uvm_test_top", "dtcm_obi_vif", dtcm_obi);
    uvm_config_db #(virtual axi_if)::set(null, "uvm_test_top", "core_axi_vif", core_axi);
    uvm_config_db #(virtual axi_if)::set(null, "uvm_test_top", "dma_axi_vif", dma_axi);
    uvm_config_db #(virtual axi_if)::set(null, "uvm_test_top", "l2_axi0_vif", l2_axi[0]);
    uvm_config_db #(virtual axi_if)::set(null, "uvm_test_top", "l2_axi1_vif", l2_axi[1]);
    uvm_config_db #(virtual axil_if)::set(null, "uvm_test_top", "timer_vif", periph[CTRL_SLV_TIMER]);
    uvm_config_db #(virtual axil_if)::set(null, "uvm_test_top", "dma_vif", periph[CTRL_SLV_DMA]);
    uvm_config_db #(virtual axil_if)::set(null, "uvm_test_top", "cop_vif", periph[CTRL_SLV_COPROC]);
    uvm_config_db #(virtual axil_if)::set(null, "uvm_test_top", "gpio_vif", periph[CTRL_SLV_GPIO]);
    uvm_config_db #(virtual axis_if)::set(null, "uvm_test_top", "a_vif", a_if);
    uvm_config_db #(virtual axis_if)::set(null, "uvm_test_top", "b_vif", b_if);
    uvm_config_db #(virtual axis_if)::set(null, "uvm_test_top", "c_vif", c_if);
    uvm_config_db #(virtual top_irq_if)::set(null, "uvm_test_top", "irq_vif", irq);
    uvm_config_db #(virtual top_retire_if)::set(null, "uvm_test_top", "retire_vif", retire);
    run_test();
  end

  // UVM ends with exit status 0 even after UVM_ERROR or UVM_FATAL: turn them into a simulator
  // error, so the run fails (verif/README.md).
  final begin : exit_status
    uvm_report_server server;
    int unsigned      errors;
    server = uvm_report_server::get_server();
    errors = server.get_severity_count(UVM_ERROR) + server.get_severity_count(UVM_FATAL);
    if (errors != 0) $error("%0d UVM_ERROR or UVM_FATAL reports", errors);
  end

endmodule
