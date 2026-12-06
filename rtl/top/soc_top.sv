// SoC top (rtl/top/README.md): the RV32 core, its fetch path (Boot ROM, I-TCM), the D-TCM, the
// interconnect, the two L2 banks, the DMA, the matrix coprocessor, the timer and the GPIO.
//
//   rv32_core fetch -> bus_fetch_demux -+-> mem_bootrom (Boot ROM, logic)       0x0000_0000
//                                       +-> mem_tcm I-TCM (HoldRdata)          0x1000_0000
//   rv32_core data  -> bus_top -+-> mem_tcm D-TCM                              0x1001_0000
//   dma_top AXI4    ->          +-> mem_l2_bank x2 (AXI4 data crossbar)        0x2000_0000
//                               +-> AXI4-Lite: periph_timer, dma_top, coproc_top, periph_gpio
//                                                                              0x4000_0000..3000
//   dma_top A, B streams -> coproc_top -> C stream -> dma_top
//   periph_timer irq_o -> irq_timer_i (MTIP); dma_top irq_o -> irq_external_i (MEIP)
//
// Clocks and resets: clk_i for everything but the systolic array, which runs on clk_acc_i inside
// coproc_top, the only clock-domain crossing. rst_ni is asynchronous and active low; prim_rst_sync
// releases it on clk_i, and coproc_top releases its own copy on clk_acc_i. There is no separate
// reset for the array.
//
// The I-TCM has no write path in the SoC: testbenches load the program through its backdoor
// (bd_write), as the D-TCM and the L2 banks, before they release reset. gpio_o is the observable
// output of a run: the programs end by writing 0x8000_0000 | code to it (0: pass).
module soc_top
  import soc_pkg::*;
(
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        clk_acc_i,

  input  logic [31:0] gpio_i,
  output logic [31:0] gpio_o
);

  // ---- Reset ------------------------------------------------------------------------------------

  logic rst_n;

  prim_rst_sync u_rst_sync (
    .clk_i (clk_i ),
    .rst_ni(rst_ni),
    .rst_no(rst_n )
  );

  // ---- Core -------------------------------------------------------------------------------------

  logic        instr_req, instr_err;
  logic [31:0] instr_addr, instr_rdata;
  obi_req_t    core_req;
  obi_rsp_t    core_rsp;
  logic        irq_timer, irq_external;

  rv32_core #(
    .BootAddr(BOOT_ROM_BASE)
  ) u_core (
    .clk_i         (clk_i          ),
    .rst_ni        (rst_n          ),
    .instr_req_o   (instr_req      ),
    .instr_addr_o  (instr_addr     ),
    .instr_rdata_i (instr_rdata    ),
    .instr_err_i   (instr_err      ),
    .data_req_o    (core_req.req   ),
    .data_gnt_i    (core_rsp.gnt   ),
    .data_addr_o   (core_req.addr  ),
    .data_we_o     (core_req.we    ),
    .data_be_o     (core_req.be    ),
    .data_wdata_o  (core_req.wdata ),
    .data_rvalid_i (core_rsp.rvalid),
    .data_rdata_i  (core_rsp.rdata ),
    .data_err_i    (core_rsp.err   ),
    .irq_timer_i   (irq_timer      ),
    .irq_external_i(irq_external   )
  );

  // ---- Fetch path: Boot ROM and I-TCM ---------------------------------------------------------

  logic [FETCH_NUM_TGT-1:0]       fetch_req;
  logic [31:0]                    fetch_addr;
  logic [FETCH_NUM_TGT-1:0][31:0] fetch_rdata;
  obi_rsp_t                       itcm_rsp;

  bus_fetch_demux u_fetch (
    .clk_i        (clk_i      ),
    .rst_ni       (rst_n      ),
    .instr_req_i  (instr_req  ),
    .instr_addr_i (instr_addr ),
    .instr_rdata_o(instr_rdata),
    .instr_err_o  (instr_err  ),
    .tgt_req_o    (fetch_req  ),
    .tgt_addr_o   (fetch_addr ),
    .tgt_rdata_i  (fetch_rdata)
  );

  mem_bootrom u_bootrom (
    .clk_i  (clk_i                     ),
    .rst_ni (rst_n                     ),
    .req_i  (fetch_req[FETCH_TGT_ROM]  ),
    .addr_i (fetch_addr                ),
    .rdata_o(fetch_rdata[FETCH_TGT_ROM])
  );

  mem_tcm #(
    .SizeBytes(ITCM_SIZE),
    .HoldRdata(1'b1     )
  ) u_itcm (
    .clk_i    (clk_i                                                                      ),
    .rst_ni   (rst_n                                                                      ),
    .obi_req_i('{req: fetch_req[FETCH_TGT_ITCM], addr: fetch_addr, we: 1'b0, be: 4'hF, wdata: '0}),
    .obi_rsp_o(itcm_rsp                                                                   )
  );

  assign fetch_rdata[FETCH_TGT_ITCM] = itcm_rsp.rdata;

  // ---- Interconnect -----------------------------------------------------------------------------

  obi_req_t                        dtcm_req;
  obi_rsp_t                        dtcm_rsp;
  axi_mst_req_t                    dma_req;
  axi_mst_rsp_t                    dma_rsp;
  axi_slv_req_t [DATA_NUM_SLV-1:0] l2_req;
  axi_slv_rsp_t [DATA_NUM_SLV-1:0] l2_rsp;
  axil_req_t    [CTRL_NUM_SLV-1:0] periph_req;
  axil_rsp_t    [CTRL_NUM_SLV-1:0] periph_rsp;

  bus_top u_bus (
    .clk_i       (clk_i     ),
    .rst_ni      (rst_n     ),
    .core_req_i  (core_req  ),
    .core_rsp_o  (core_rsp  ),
    .dtcm_req_o  (dtcm_req  ),
    .dtcm_rsp_i  (dtcm_rsp  ),
    .dma_req_i   (dma_req   ),
    .dma_rsp_o   (dma_rsp   ),
    .l2_req_o    (l2_req    ),
    .l2_rsp_i    (l2_rsp    ),
    .periph_req_o(periph_req),
    .periph_rsp_i(periph_rsp)
  );

  // ---- Memories ---------------------------------------------------------------------------------

  mem_tcm #(
    .SizeBytes(DTCM_SIZE),
    .HoldRdata(1'b0     )
  ) u_dtcm (
    .clk_i    (clk_i   ),
    .rst_ni   (rst_n   ),
    .obi_req_i(dtcm_req),
    .obi_rsp_o(dtcm_rsp)
  );

  for (genvar b = 0; b < DATA_NUM_SLV; b++) begin : gen_l2
    mem_l2_bank #(
      .SizeBytes(L2_BANK_SIZE)
    ) u_bank (
      .clk_i    (clk_i    ),
      .rst_ni   (rst_n    ),
      .axi_req_i(l2_req[b]),
      .axi_rsp_o(l2_rsp[b])
    );
  end

  // ---- DMA and coprocessor ----------------------------------------------------------------------

  logic [dma_pkg::AB_STREAM_W-1:0] a_tdata, b_tdata;
  logic [dma_pkg::C_STREAM_W-1:0]  c_tdata;
  logic                            a_tvalid, a_tready, b_tvalid, b_tready, c_tvalid, c_tready;

  dma_top #(
    .reg_req_t(axil_req_t   ),
    .reg_rsp_t(axil_rsp_t   ),
    .axi_req_t(axi_mst_req_t),
    .axi_rsp_t(axi_mst_rsp_t)
  ) u_dma (
    .clk_i     (clk_i                   ),
    .rst_ni    (rst_n                   ),
    .reg_req_i (periph_req[CTRL_SLV_DMA]),
    .reg_rsp_o (periph_rsp[CTRL_SLV_DMA]),
    .axi_req_o (dma_req                 ),
    .axi_rsp_i (dma_rsp                 ),
    .a_tdata_o (a_tdata                 ),
    .a_tvalid_o(a_tvalid                ),
    .a_tready_i(a_tready                ),
    .b_tdata_o (b_tdata                 ),
    .b_tvalid_o(b_tvalid                ),
    .b_tready_i(b_tready                ),
    .c_tdata_i (c_tdata                 ),
    .c_tvalid_i(c_tvalid                ),
    .c_tready_o(c_tready                ),
    .irq_o     (irq_external            )
  );

  // The coprocessor register port has separate AXI4-Lite signals and a 12-bit address.
  axil_req_t cop_req;
  axil_rsp_t cop_rsp;

  assign cop_req                     = periph_req[CTRL_SLV_COPROC];
  assign periph_rsp[CTRL_SLV_COPROC] = cop_rsp;

  coproc_top #(
    .CDataWidth(dma_pkg::C_STREAM_W)
  ) u_coproc (
    .clk_i           (clk_i                ),
    .rst_ni          (rst_n                ),
    .clk_acc_i       (clk_acc_i            ),
    .s_axil_awaddr_i (cop_req.aw.addr[11:0]),
    .s_axil_awvalid_i(cop_req.aw_valid     ),
    .s_axil_awready_o(cop_rsp.aw_ready     ),
    .s_axil_wdata_i  (cop_req.w.data       ),
    .s_axil_wstrb_i  (cop_req.w.strb       ),
    .s_axil_wvalid_i (cop_req.w_valid      ),
    .s_axil_wready_o (cop_rsp.w_ready      ),
    .s_axil_bresp_o  (cop_rsp.b.resp       ),
    .s_axil_bvalid_o (cop_rsp.b_valid      ),
    .s_axil_bready_i (cop_req.b_ready      ),
    .s_axil_araddr_i (cop_req.ar.addr[11:0]),
    .s_axil_arvalid_i(cop_req.ar_valid     ),
    .s_axil_arready_o(cop_rsp.ar_ready     ),
    .s_axil_rdata_o  (cop_rsp.r.data       ),
    .s_axil_rresp_o  (cop_rsp.r.resp       ),
    .s_axil_rvalid_o (cop_rsp.r_valid      ),
    .s_axil_rready_i (cop_req.r_ready      ),
    .a_tdata_i       (a_tdata              ),
    .a_tvalid_i      (a_tvalid             ),
    .a_tready_o      (a_tready             ),
    .b_tdata_i       (b_tdata              ),
    .b_tvalid_i      (b_tvalid             ),
    .b_tready_o      (b_tready             ),
    .c_tdata_o       (c_tdata              ),
    .c_tvalid_o      (c_tvalid             ),
    .c_tready_i      (c_tready             )
  );

  // ---- Peripherals ------------------------------------------------------------------------------

  periph_timer u_timer (
    .clk_i    (clk_i                     ),
    .rst_ni   (rst_n                     ),
    .reg_req_i(periph_req[CTRL_SLV_TIMER]),
    .reg_rsp_o(periph_rsp[CTRL_SLV_TIMER]),
    .irq_o    (irq_timer                 )
  );

  periph_gpio u_gpio (
    .clk_i    (clk_i                    ),
    .rst_ni   (rst_n                    ),
    .reg_req_i(periph_req[CTRL_SLV_GPIO]),
    .reg_rsp_o(periph_rsp[CTRL_SLV_GPIO]),
    .gpio_i   (gpio_i                   ),
    .gpio_o   (gpio_o                   )
  );

endmodule
