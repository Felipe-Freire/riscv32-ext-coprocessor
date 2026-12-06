// UVM testbench top for dma_top (verif/uvm/dma/README.md): clock, reset, AXI4-Lite master,
// active AXI4 128-bit subordinate memory model, A/B stream slaves (64-bit), C stream master
// (128-bit), interrupt pin and RTL-only SVA bindings. Supports gate-level simulation (`define GLS).
module tb_dma;

  import uvm_pkg::*;
  import dma_pkg::*;
  import axis_agent_pkg::AXIS_MAX_DW;
  import dma_test_pkg::*;
  `include "uvm_macros.svh"

  dma_tb_if tb_if ();

  initial begin : gen_clk
    wait (tb_if.clocks_on);
    forever #(tb_if.sys_period / 2) tb_if.clk = ~tb_if.clk;
  end

  axil_if axil (.clk_i(tb_if.clk), .rst_ni(tb_if.rst_n));
  axi_if  axi  (.clk_i(tb_if.clk), .rst_ni(tb_if.rst_n));
  axis_if a_if (.clk_i(tb_if.clk), .rst_ni(tb_if.rst_n));
  axis_if b_if (.clk_i(tb_if.clk), .rst_ni(tb_if.rst_n));
  axis_if c_if (.clk_i(tb_if.clk), .rst_ni(tb_if.rst_n));

  // Pack / unpack AXI4-Lite and AXI4 structs with InDelay on DUT inputs for GLS+SDF hold safety.
  localparam time InDelay = 1ns;

  dma_axil_req_t reg_req, reg_req_d;
  dma_axil_rsp_t reg_rsp;
  dma_axi_req_t  axi_req;
  dma_axi_rsp_t  axi_rsp, axi_rsp_d;

  logic [AB_STREAM_W-1:0] a_tdata, b_tdata;
  logic                   a_tready_d, b_tready_d;
  logic [C_STREAM_W-1:0]  c_tdata_d;
  logic                   c_tvalid_d;
  logic                   rst_n_d;

  always_comb begin : pack_reqs
    reg_req          = '0;
    reg_req.aw.addr  = axil.awaddr[AXIL_ADDR_W-1:0];
    reg_req.aw.prot  = 3'b000;
    reg_req.aw_valid = axil.awvalid;
    reg_req.w.data   = axil.wdata;
    reg_req.w.strb   = axil.wstrb;
    reg_req.w_valid  = axil.wvalid;
    reg_req.b_ready  = axil.bready;
    reg_req.ar.addr  = axil.araddr[AXIL_ADDR_W-1:0];
    reg_req.ar.prot  = 3'b000;
    reg_req.ar_valid = axil.arvalid;
    reg_req.r_ready  = axil.rready;

    axi_rsp          = '0;
    axi_rsp.aw_ready = axi.aw_ready;
    axi_rsp.w_ready  = axi.w_ready;
    axi_rsp.b.id     = axi.b_id[AXI_ID_W-1:0];
    axi_rsp.b.resp   = axi.b_resp;
    axi_rsp.b_valid  = axi.b_valid;
    axi_rsp.ar_ready = axi.ar_ready;
    axi_rsp.r.id     = axi.r_id[AXI_ID_W-1:0];
    axi_rsp.r.data   = axi.r_data;
    axi_rsp.r.resp   = axi.r_resp;
    axi_rsp.r.last   = axi.r_last;
    axi_rsp.r_valid  = axi.r_valid;
  end

  assign #InDelay rst_n_d    = tb_if.rst_n;
  assign #InDelay reg_req_d  = reg_req;
  assign #InDelay axi_rsp_d  = axi_rsp;
  assign #InDelay a_tready_d = a_if.tready;
  assign #InDelay b_tready_d = b_if.tready;
  assign #InDelay c_tdata_d  = c_if.tdata[C_STREAM_W-1:0];
  assign #InDelay c_tvalid_d = c_if.tvalid;

  assign axil.awready = reg_rsp.aw_ready;
  assign axil.wready  = reg_rsp.w_ready;
  assign axil.bresp   = reg_rsp.b.resp;
  assign axil.bvalid  = reg_rsp.b_valid;
  assign axil.arready = reg_rsp.ar_ready;
  assign axil.rdata   = reg_rsp.r.data;
  assign axil.rresp   = reg_rsp.r.resp;
  assign axil.rvalid  = reg_rsp.r_valid;

  assign axi.aw_id    = 8'(axi_req.aw.id);
  assign axi.aw_addr  = axi_req.aw.addr;
  assign axi.aw_len   = axi_req.aw.len;
  assign axi.aw_size  = axi_req.aw.size;
  assign axi.aw_burst = axi_req.aw.burst;
  assign axi.aw_valid = axi_req.aw_valid;
  assign axi.w_data   = axi_req.w.data;
  assign axi.w_strb   = axi_req.w.strb;
  assign axi.w_last   = axi_req.w.last;
  assign axi.w_valid  = axi_req.w_valid;
  assign axi.b_ready  = axi_req.b_ready;
  assign axi.ar_id    = 8'(axi_req.ar.id);
  assign axi.ar_addr  = axi_req.ar.addr;
  assign axi.ar_len   = axi_req.ar.len;
  assign axi.ar_size  = axi_req.ar.size;
  assign axi.ar_burst = axi_req.ar.burst;
  assign axi.ar_valid = axi_req.ar_valid;
  assign axi.r_ready  = axi_req.r_ready;

  assign a_if.tdata   = AXIS_MAX_DW'(a_tdata);
  assign b_if.tdata   = AXIS_MAX_DW'(b_tdata);

  dma_top dut (
    .clk_i     (tb_if.clk   ),
    .rst_ni    (rst_n_d     ),
    .reg_req_i (reg_req_d   ),
    .reg_rsp_o (reg_rsp     ),
    .axi_req_o (axi_req     ),
    .axi_rsp_i (axi_rsp_d   ),
    .a_tdata_o (a_tdata     ),
    .a_tvalid_o(a_if.tvalid ),
    .a_tready_i(a_tready_d  ),
    .b_tdata_o (b_tdata     ),
    .b_tvalid_o(b_if.tvalid ),
    .b_tready_i(b_tready_d  ),
    .c_tdata_i (c_tdata_d   ),
    .c_tvalid_i(c_tvalid_d  ),
    .c_tready_o(c_if.tready ),
    .irq_o     (tb_if.irq_o )
  );

`ifndef GLS
  assign tb_if.dma_busy       = dut.u_regs.busy_q;
  assign tb_if.ch_start       = dut.ch_start;
  assign tb_if.ch_done        = dut.ch_done;
  assign tb_if.ch_err         = dut.ch_err;
  assign tb_if.rd_a_state     = dut.u_ch_a.state_q;
  assign tb_if.rd_b_state     = dut.u_ch_b.state_q;
  assign tb_if.wr_c_state     = dut.u_ch_c.state_q;
  assign tb_if.addr_state     = {dut.u_ch_c.u_addr_gen.state_q,
                                 dut.u_ch_b.u_addr_gen.state_q,
                                 dut.u_ch_a.u_addr_gen.state_q};
  assign tb_if.rd_ar_valid    = dut.rd_ar_valid;
  assign tb_if.ar_prio_q      = dut.ar_prio_q;
  assign tb_if.ar_lock_q      = dut.ar_lock_q;
  assign tb_if.rd_a_fifo_cnt  = dut.u_ch_a.fifo_cnt_q;
  assign tb_if.rd_b_fifo_cnt  = dut.u_ch_b.fifo_cnt_q;
  assign tb_if.wr_c_fifo_cnt  = dut.u_ch_c.fifo_cnt_q;
  assign tb_if.rd_a_fifo_push = dut.u_ch_a.fifo_push;
  assign tb_if.rd_a_fifo_pop  = dut.u_ch_a.fifo_pop;
  assign tb_if.rd_b_fifo_push = dut.u_ch_b.fifo_push;
  assign tb_if.rd_b_fifo_pop  = dut.u_ch_b.fifo_pop;
  assign tb_if.wr_c_fifo_push = dut.u_ch_c.fifo_push;
  assign tb_if.wr_c_fifo_pop  = dut.u_ch_c.fifo_pop;
  assign tb_if.rd_a_odd_pop   = dut.u_ch_a.stream_fire && !dut.u_ch_a.half_sel_q &&
                                dut.u_ch_a.last_row_beat64;
  assign tb_if.rd_b_odd_pop   = dut.u_ch_b.stream_fire && !dut.u_ch_b.half_sel_q &&
                                dut.u_ch_b.last_row_beat64;
`else
  assign tb_if.dma_busy       = 3'b000;
  assign tb_if.ch_start       = 3'b000;
  assign tb_if.ch_done        = 3'b000;
  assign tb_if.ch_err         = 3'b000;
  assign tb_if.rd_a_state     = 3'b000;
  assign tb_if.rd_b_state     = 3'b000;
  assign tb_if.wr_c_state     = 3'b000;
  assign tb_if.addr_state     = 3'b000;
  assign tb_if.rd_ar_valid    = 2'b00;
  assign tb_if.ar_prio_q      = 1'b0;
  assign tb_if.ar_lock_q      = 1'b0;
  assign tb_if.rd_a_fifo_cnt  = 5'd0;
  assign tb_if.rd_b_fifo_cnt  = 5'd0;
  assign tb_if.wr_c_fifo_cnt  = 5'd0;
  assign tb_if.rd_a_fifo_push = 1'b0;
  assign tb_if.rd_a_fifo_pop  = 1'b0;
  assign tb_if.rd_b_fifo_push = 1'b0;
  assign tb_if.rd_b_fifo_pop  = 1'b0;
  assign tb_if.wr_c_fifo_push = 1'b0;
  assign tb_if.wr_c_fifo_pop  = 1'b0;
  assign tb_if.rd_a_odd_pop   = 1'b0;
  assign tb_if.rd_b_odd_pop   = 1'b0;
`endif

  initial begin
    uvm_config_db #(virtual dma_tb_if)::set(null, "uvm_test_top", "tb_vif", tb_if);
    uvm_config_db #(virtual axil_if)::set(null, "uvm_test_top", "axil_vif", axil);
    uvm_config_db #(virtual axi_if)::set(null, "uvm_test_top", "axi_vif", axi);
    uvm_config_db #(virtual axis_if)::set(null, "uvm_test_top", "a_vif", a_if);
    uvm_config_db #(virtual axis_if)::set(null, "uvm_test_top", "b_vif", b_if);
    uvm_config_db #(virtual axis_if)::set(null, "uvm_test_top", "c_vif", c_if);
    run_test();
  end

  // Turn UVM_ERROR / UVM_FATAL into simulator $error so check_sim.py catches failures.
  final begin : exit_status
    uvm_report_server server;
    int unsigned      errors;
    server = uvm_report_server::get_server();
    errors = server.get_severity_count(UVM_ERROR) + server.get_severity_count(UVM_FATAL);
    if (errors != 0) $error("%0d UVM_ERROR or UVM_FATAL reports", errors);
  end

endmodule
