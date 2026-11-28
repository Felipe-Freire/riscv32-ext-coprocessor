// periph_gpio: the GPIO of rtl/periph/README.md#gpio, through its AXI4-Lite port.
//
//   1. reset: gpio_o is 0 and known;
//   2. GPIO_OUT: writes with full and partial WSTRB drive gpio_o in the cycle after the write is
//      taken, and read back;
//   3. GPIO_IN: a read taken in the cycle after gpio_i changes still returns the old value, one
//      taken three cycles later the new one (two-flop synchronizer);
//   4. SLVERR for a write to GPIO_IN and for offsets outside the two registers, with gpio_o
//      unchanged;
//   5. random writes and reads with a reference of GPIO_OUT.
module tb_periph_gpio;
  import soc_pkg::*;

  localparam time InDelay = 1ns;   // inputs change this long after the edge

  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;

  axil_req_t   req, req_d;
  axil_rsp_t   rsp;
  logic [31:0] gpio_in = '0, gpio_in_d, gpio_out;

  assign #InDelay req_d     = req;
  assign #InDelay gpio_in_d = gpio_in;

  periph_gpio u_dut (
    .clk_i    (clk      ),
    .rst_ni   (rst_n    ),
    .reg_req_i(req_d    ),
    .reg_rsp_o(rsp      ),
    .gpio_i   (gpio_in_d),
    .gpio_o   (gpio_out )
  );

  int checks = 0, errors = 0;

  function automatic void check(input bit cond, input string msg);
    checks++;
    if (!cond) begin
      errors++;
      $error("%s", msg);
    end
  endfunction

  task automatic write(input logic [11:0] off, input logic [31:0] data, input logic [3:0] strb,
                       output logic [1:0] resp);
    req.aw       = '{addr: GPIO_BASE + off, prot: '0};
    req.w        = '{data: data, strb: strb};
    req.aw_valid = 1'b1;
    req.w_valid  = 1'b1;
    req.b_ready  = 1'b1;
    do @(posedge clk); while (!(req_d.aw_valid && rsp.aw_ready));
    #InDelay;
    req.aw_valid = 1'b0;
    req.w_valid  = 1'b0;
    do @(posedge clk); while (!rsp.b_valid);
    resp = rsp.b.resp;
    #InDelay;
    req.b_ready = 1'b0;
  endtask

  // The read is taken at the first edge after the call (the port is idle between accesses).
  task automatic read(input logic [11:0] off, output logic [31:0] data, output logic [1:0] resp);
    req.ar       = '{addr: GPIO_BASE + off, prot: '0};
    req.ar_valid = 1'b1;
    req.r_ready  = 1'b1;
    do @(posedge clk); while (!(req_d.ar_valid && rsp.ar_ready));
    #InDelay;
    req.ar_valid = 1'b0;
    do @(posedge clk); while (!rsp.r_valid);
    data = rsp.r.data;
    resp = rsp.r.resp;
    #InDelay;
    req.r_ready = 1'b0;
  endtask

  localparam logic [11:0] BadOffsets [4] = '{12'h008, 12'h00C, 12'h100, 12'hFFC};

  initial begin
    logic [31:0] data, model;
    logic [1:0]  resp;

    req = '0;
    repeat (3) @(posedge clk);
    #InDelay;
    rst_n = 1'b1;

    // 1. Reset.
    check(gpio_out === 32'h0, $sformatf("gpio_o %h after reset", gpio_out));

    // 2. GPIO_OUT.
    write(12'h000, 32'hDEAD_BEEF, 4'hF, resp);
    check(resp == 2'b00 && gpio_out === 32'hDEAD_BEEF, $sformatf("gpio_o %h, resp %0d", gpio_out, resp));
    write(12'h000, 32'h1234_5678, 4'b1001, resp);
    check(gpio_out === 32'h12AD_BE78, $sformatf("gpio_o %h after a write of bytes 0 and 3", gpio_out));
    read(12'h000, data, resp);
    check(resp == 2'b00 && data === 32'h12AD_BE78, $sformatf("GPIO_OUT read %h", data));
    model = 32'h12AD_BE78;

    // 3. GPIO_IN: two cycles of synchronization.
    gpio_in = 32'hCAFE_0001;
    repeat (4) @(posedge clk);
    #InDelay;
    gpio_in = 32'h5A5A_A5A5;
    read(12'h004, data, resp);                 // taken one edge after gpio_i changed
    check(resp == 2'b00 && data === 32'hCAFE_0001,
          $sformatf("GPIO_IN read %h one cycle after the change, expected the old value", data));
    @(posedge clk);
    #InDelay;
    read(12'h004, data, resp);                 // taken four edges after the change
    check(data === 32'h5A5A_A5A5, $sformatf("GPIO_IN read %h, expected the new value", data));

    // 4. Errors.
    write(12'h004, 32'hFFFF_FFFF, 4'hF, resp);
    check(resp == 2'b10, $sformatf("write of GPIO_IN answered %0d, expected SLVERR", resp));
    foreach (BadOffsets[i]) begin
      write(BadOffsets[i], 32'hFFFF_FFFF, 4'hF, resp);
      check(resp == 2'b10, $sformatf("write of 0x%03h answered %0d", BadOffsets[i], resp));
      read(BadOffsets[i], data, resp);
      check(resp == 2'b10, $sformatf("read of 0x%03h answered %0d", BadOffsets[i], resp));
    end
    check(gpio_out === model, $sformatf("gpio_o %h changed by rejected writes", gpio_out));

    // 5. Random.
    for (int i = 0; i < 300; i++) begin
      automatic logic [31:0] wdata = $urandom();
      automatic logic [3:0]  strb  = 4'($urandom());
      if ($urandom_range(1)) begin
        write(12'h000, wdata, strb, resp);
        for (int b = 0; b < 4; b++) if (strb[b]) model[8*b +: 8] = wdata[8*b +: 8];
        check(resp == 2'b00 && gpio_out === model, $sformatf("gpio_o %h, expected %h", gpio_out, model));
      end else begin
        gpio_in = $urandom();
        repeat (3) @(posedge clk);
        #InDelay;
        read(12'h004, data, resp);
        check(data === gpio_in, $sformatf("GPIO_IN read %h, gpio_i %h", data, gpio_in));
        read(12'h000, data, resp);
        check(data === model, $sformatf("GPIO_OUT read %h, expected %h", data, model));
      end
    end

    if (errors != 0) $fatal(1, "%0d of %0d checks failed", errors, checks);
    $display("PASS: %0d checks", checks);
    $finish;
  end

  initial begin
    #1ms;
    $fatal(1, "timeout");
  end

endmodule
