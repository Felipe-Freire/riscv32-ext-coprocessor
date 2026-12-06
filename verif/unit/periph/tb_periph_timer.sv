// periph_timer: the machine timer of rtl/periph/README.md#timer, through its AXI4-Lite port.
//
// A reference model of mtime and mtimecmp runs beside the DUT, updated at every edge with the
// writes the DUT takes, and checks every cycle:
//   - irq_o, one cycle after mtime >= mtimecmp changes (the registered comparison);
//   - every read: the value of the register at the edge that took the read, and OKAY;
// through these sequences (TMR-01, TMR-02 of the verification plan):
//   1. reset: mtime counts from 0, mtimecmp is 0xFFFF_FFFF_FFFF_FFFF, irq low;
//   2. the 64-bit read of the software procedure (HI, LO, HI) across a rollover of the low half;
//   3. mtimecmp written the safe way (LO = all ones, HI, LO): no spurious interrupt on the way,
//      then irq high from mtime >= mtimecmp on, and low again when a larger mtimecmp is written;
//   4. writes with partial WSTRB to each register;
//   5. SLVERR for reads and writes of offsets outside the four registers, with nothing changed;
//   6. random reads and writes of the four registers with random response backpressure.
module tb_periph_timer;
  import soc_pkg::*;

  localparam time InDelay = 1ns;   // inputs change this long after the edge

  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;

  axil_req_t req, req_d;
  axil_rsp_t rsp;
  logic      irq;

  assign #InDelay req_d = req;

  periph_timer u_dut (
    .clk_i    (clk  ),
    .rst_ni   (rst_n),
    .reg_req_i(req_d),
    .reg_rsp_o(rsp  ),
    .irq_o    (irq  )
  );

  int checks = 0, errors = 0;

  function automatic void check(input bit cond, input string msg);
    checks++;
    if (!cond) begin
      errors++;
      $error("%s", msg);
    end
  endfunction

  // ---- Reference model ----------------------------------------------------------------------

  logic [63:0] ref_mtime = '0, ref_cmp = '1;
  logic        ref_irq = 1'b0;

  function automatic logic [31:0] masked(input logic [31:0] old_val, input logic [31:0] data,
                                         input logic [3:0] strb);
    for (int i = 0; i < 4; i++) if (strb[i]) old_val[8*i +: 8] = data[8*i +: 8];
    return old_val;
  endfunction

  // Every edge, as the DUT: count, apply the write it takes, register the comparison. The read
  // data of a read the DUT takes at this edge is the register before the edge.
  logic [31:0] exp_rdata_q;
  always @(posedge clk) begin : model
    logic [63:0] mtime, cmp;
    logic [11:0] off;
    if (!rst_n) begin
      ref_mtime <= '0;
      ref_cmp   <= '1;
      ref_irq   <= 1'b0;
    end else begin
      mtime = ref_mtime + 1;
      cmp   = ref_cmp;
      if (req_d.aw_valid && rsp.aw_ready) begin
        off = req_d.aw.addr[11:0];
        unique case (off)
          12'h000: mtime[31:0]  = masked(ref_mtime[31:0],  req_d.w.data, req_d.w.strb);
          12'h004: mtime[63:32] = masked(ref_mtime[63:32], req_d.w.data, req_d.w.strb);
          12'h008: cmp[31:0]    = masked(ref_cmp[31:0],    req_d.w.data, req_d.w.strb);
          12'h00C: cmp[63:32]   = masked(ref_cmp[63:32],   req_d.w.data, req_d.w.strb);
          default: ;
        endcase
      end
      if (req_d.ar_valid && rsp.ar_ready) begin
        unique case (req_d.ar.addr[11:0])
          12'h000: exp_rdata_q <= ref_mtime[31:0];
          12'h004: exp_rdata_q <= ref_mtime[63:32];
          12'h008: exp_rdata_q <= ref_cmp[31:0];
          12'h00C: exp_rdata_q <= ref_cmp[63:32];
          default: exp_rdata_q <= '0;
        endcase
      end
      ref_irq   <= ref_mtime >= ref_cmp;
      ref_mtime <= mtime;
      ref_cmp   <= cmp;
    end
  end

  always @(negedge clk) begin : irq_check
    if (rst_n) check(irq === ref_irq, $sformatf("irq %b, expected %b (mtime %0d, mtimecmp %0d)", irq,
                                                ref_irq, ref_mtime, ref_cmp));
  end

  // ---- AXI4-Lite master ---------------------------------------------------------------------

  int unsigned max_ready_wait = 0;  // response backpressure: up to this many cycles

  task automatic write(input logic [11:0] off, input logic [31:0] data, input logic [3:0] strb,
                       output logic [1:0] resp);
    req.aw       = '{addr: TIMER_BASE + off, prot: '0};
    req.w        = '{data: data, strb: strb};
    req.aw_valid = 1'b1;
    req.w_valid  = 1'b1;
    do @(posedge clk); while (!(req_d.aw_valid && rsp.aw_ready));
    #InDelay;
    req.aw_valid = 1'b0;
    req.w_valid  = 1'b0;
    repeat ($urandom_range(max_ready_wait)) @(posedge clk);
    #InDelay;
    req.b_ready = 1'b1;
    do @(posedge clk); while (!rsp.b_valid);
    resp = rsp.b.resp;
    #InDelay;
    req.b_ready = 1'b0;
  endtask

  task automatic read(input logic [11:0] off, output logic [31:0] data, output logic [1:0] resp);
    req.ar       = '{addr: TIMER_BASE + off, prot: '0};
    req.ar_valid = 1'b1;
    do @(posedge clk); while (!(req_d.ar_valid && rsp.ar_ready));
    #InDelay;
    req.ar_valid = 1'b0;
    repeat ($urandom_range(max_ready_wait)) @(posedge clk);
    #InDelay;
    req.r_ready = 1'b1;
    do @(posedge clk); while (!rsp.r_valid);
    data = rsp.r.data;
    resp = rsp.r.resp;
    check(data === exp_rdata_q, $sformatf("read of 0x%03h returned %h, expected %h", off, data,
                                          exp_rdata_q));
    #InDelay;
    req.r_ready = 1'b0;
  endtask

  task automatic write_ok(input logic [11:0] off, input logic [31:0] data);
    logic [1:0] resp;
    write(off, data, 4'hF, resp);
    check(resp == 2'b00, $sformatf("write of 0x%03h answered %0d", off, resp));
  endtask

  task automatic read_ok(input logic [11:0] off, output logic [31:0] data);
    logic [1:0] resp;
    read(off, data, resp);
    check(resp == 2'b00, $sformatf("read of 0x%03h answered %0d", off, resp));
  endtask

  // The software procedure: HI, LO, HI until both HI agree.
  task automatic read_mtime(output logic [63:0] value);
    logic [31:0] hi, lo, hi2;
    do begin
      read_ok(12'h004, hi);
      read_ok(12'h000, lo);
      read_ok(12'h004, hi2);
    end while (hi != hi2);
    value = {hi, lo};
  endtask

  // ---- Test ---------------------------------------------------------------------------------

  localparam logic [11:0] BadOffsets [4] = '{12'h010, 12'h014, 12'h100, 12'hFFC};

  initial begin
    logic [31:0] data;
    logic [63:0] t0, t1, value;
    logic [1:0]  resp;

    req = '0;
    repeat (3) @(posedge clk);
    #InDelay;
    rst_n = 1'b1;

    // 1. Reset values.
    read_ok(12'h008, data);
    check(data == 32'hFFFF_FFFF, "MTIMECMP_LO reset");
    read_ok(12'h00C, data);
    check(data == 32'hFFFF_FFFF, "MTIMECMP_HI reset");
    read_mtime(t0);
    check(t0 > 0 && t0 < 100, $sformatf("mtime %0d shortly after reset", t0));
    check(!irq, "irq high after reset");

    // 2. A rollover of the low half between the reads.
    write_ok(12'h004, 32'h0000_0001);
    write_ok(12'h000, 32'hFFFF_FFF0);
    repeat (20) @(posedge clk);
    read_mtime(value);
    check(value[63:32] == 32'h0000_0002 && value[31:0] < 32'h100,
          $sformatf("mtime %h after the low half rolled over", value));

    // 3. mtimecmp the safe way, a little ahead of mtime: no interrupt on the way, then irq high.
    read_mtime(t0);
    write_ok(12'h008, 32'hFFFF_FFFF);
    write_ok(12'h00C, t0[63:32]);
    write_ok(12'h008, t0[31:0] + 32'd200);
    check(!irq, "irq high before mtime reaches mtimecmp");
    wait (irq);
    read_mtime(t1);
    check(t1 >= t0 + 200, $sformatf("irq high at mtime %0d, mtimecmp %0d", t1, t0 + 200));
    // A larger mtimecmp clears it.
    write_ok(12'h00C, t1[63:32] + 32'd1);
    repeat (2) @(posedge clk);
    check(!irq, "irq still high after a larger mtimecmp");

    // 4. Partial WSTRB.
    write_ok(12'h008, 32'hFFFF_FFFF);
    begin
      logic [1:0] r;
      write(12'h008, 32'hA5A5_A5A5, 4'b0101, r);
      check(r == 2'b00, "partial write answered an error");
      read_ok(12'h008, data);
      check(data == 32'hFFA5_FFA5, $sformatf("MTIMECMP_LO %h after a write of bytes 0 and 2", data));
    end

    // 5. Offsets outside the registers.
    foreach (BadOffsets[i]) begin
      logic [11:0] off;
      off = BadOffsets[i];
      write(off, 32'h1234_5678, 4'hF, resp);
      check(resp == 2'b10, $sformatf("write of 0x%03h answered %0d, expected SLVERR", off, resp));
      read(off, data, resp);
      check(resp == 2'b10, $sformatf("read of 0x%03h answered %0d, expected SLVERR", off, resp));
    end

    // 6. Random accesses with backpressure; the model checks every read and irq.
    max_ready_wait = 3;
    for (int i = 0; i < 400; i++) begin
      logic [11:0] off;
      off = 12'($urandom_range(3) * 4);
      if ($urandom_range(1)) begin
        write(off, (off >= 12'h008 && $urandom_range(1)) ? $urandom_range(0, 2000) : $urandom(),
              4'($urandom()), resp);
        check(resp == 2'b00, "random write answered an error");
      end else begin
        read(off, data, resp);
        check(resp == 2'b00, "random read answered an error");
      end
    end

    repeat (4) @(posedge clk);
    if (errors != 0) $fatal(1, "%0d of %0d checks failed", errors, checks);
    $display("PASS: %0d checks", checks);
    $finish;
  end

  initial begin
    #2ms;
    $fatal(1, "timeout");
  end

endmodule
