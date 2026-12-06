// GPIO system-level checker and coverage (GPIO-01..03, SYS-08, SYS-14).
//
// Watches the GPIO AXI4-Lite port together with the external pins (top_tb_if):
//   - Every OKAY write to GPIO_OUT updates the mirrored output according to WSTRB and must match
//     gpio_o on the pins.
//   - Every SLVERR write (GPIO_IN or unmapped offset) must leave gpio_o unchanged.
//   - Samples cg_gpio (operations, partial byte/halfword strobes, loopback vs external stimulus).
typedef enum int {
  GpioWrOut   = 0,
  GpioRdOut   = 1,
  GpioRdIn    = 2,
  GpioWrInErr = 3,
  GpioBadRd   = 4,
  GpioBadWr   = 5
} top_gpio_op_e;

class top_gpio_monitor extends uvm_subscriber #(axil_item);

  top_env_cfg   cfg;
  bit [31:0]    exp_out;
  int unsigned  writes_ok, reads_in, slverrs;

  top_gpio_op_e cov_op;
  bit [3:0]     cov_strb;
  bit           cov_ext_drive;

  covergroup cg_gpio;
    option.per_instance = 1;
    cp_op:        coverpoint cov_op;
    cp_ext_drive: coverpoint cov_ext_drive { bins loopback = {0}; bins external = {1}; }
  endgroup

  covergroup cg_gpio_strb;
    option.per_instance = 1;
    cp_strb: coverpoint cov_strb {
      bins b0   = {4'b0001};
      bins b1   = {4'b0010};
      bins b2   = {4'b0100};
      bins b3   = {4'b1000};
      bins h_lo = {4'b0011};
      bins h_hi = {4'b1100};
      bins word = {4'b1111};
    }
  endgroup

  `uvm_component_utils(top_gpio_monitor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_gpio      = new(); cg_gpio.set_inst_name({get_full_name(), ".cg_gpio"});
    cg_gpio_strb = new(); cg_gpio_strb.set_inst_name({get_full_name(), ".cg_gpio_strb"});
  endfunction

  task run_phase(uvm_phase phase);
    forever begin
      @(negedge cfg.tb_vif.rst_n);
      exp_out = 32'h0;
    end
  endtask

  function void write(axil_item t);
    bit [11:0] off = {t.addr[11:2], 2'b00};
    bit [31:0] pin_out = cfg.tb_vif.gpio_o;

    if (t.kind == AxilWrite) begin
      if (off == 12'h000) begin
        if (t.resp != 2'b00) begin
          `uvm_error("GPIO_MON", $sformatf("GPIO_OUT write got resp %0d, expected OKAY", t.resp))
        end else begin
          for (int b = 0; b < 4; b++) if (t.strb[b]) exp_out[8*b +: 8] = t.data[8*b +: 8];
          writes_ok++;
          if (pin_out !== exp_out) begin
            `uvm_error("GPIO_MON", $sformatf("gpio_o pin 0x%08h != expected 0x%08h after write",
                                             pin_out, exp_out))
          end
        end
        cov_op = GpioWrOut;
        if (cfg.has_coverage) begin
          cov_strb = t.strb;
          cg_gpio_strb.sample();
        end
      end else begin
        slverrs++;
        if (t.resp != 2'b10) begin
          `uvm_error("GPIO_MON", $sformatf("GPIO write to 0x%03h got resp %0d, expected SLVERR",
                                           off, t.resp))
        end
        if (pin_out !== exp_out) begin
          `uvm_error("GPIO_MON", $sformatf("gpio_o changed to 0x%08h after rejected write to 0x%03h",
                                           pin_out, off))
        end
        cov_op = (off == 12'h004) ? GpioWrInErr : GpioBadWr;
      end
    end else begin
      if (off == 12'h000) begin
        if (t.resp != 2'b00 || t.data !== exp_out) begin
          `uvm_error("GPIO_MON", $sformatf("GPIO_OUT read 0x%08h resp %0d, expected 0x%08h OKAY",
                                           t.data, t.resp, exp_out))
        end
        cov_op = GpioRdOut;
      end else if (off == 12'h004) begin
        reads_in++;
        if (t.resp != 2'b00) begin
          `uvm_error("GPIO_MON", $sformatf("GPIO_IN read got resp %0d, expected OKAY", t.resp))
        end
        cov_op = GpioRdIn;
      end else begin
        slverrs++;
        if (t.resp != 2'b10) begin
          `uvm_error("GPIO_MON", $sformatf("GPIO read from 0x%03h got resp %0d, expected SLVERR",
                                           off, t.resp))
        end
        cov_op = GpioBadRd;
      end
    end

    if (cfg.has_coverage) begin
      cov_ext_drive = cfg.tb_vif.gpio_drive;
      cg_gpio.sample();
    end
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("GPIO_MON", $sformatf("GPIO_OUT writes %0d, GPIO_IN reads %0d, SLVERR %0d",
                                    writes_ok, reads_in, slverrs), UVM_LOW)
    if (cfg.has_coverage) begin
      `uvm_info("COV", $sformatf("cg_gpio %.1f %%, cg_gpio_strb %.1f %%",
                                 cg_gpio.get_coverage(), cg_gpio_strb.get_coverage()), UVM_LOW)
    end
  endfunction

endclass
