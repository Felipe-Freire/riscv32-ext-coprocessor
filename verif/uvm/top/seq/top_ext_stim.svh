// External pin stimulus objects for soc_top (verif/uvm/top/seq):
//   - top_gpio_ext_stim: drives asynchronous external patterns onto gpio_i coordinated with the
//     software handshake on gpio_o (GPIO-02, SYS-14).
//   - top_mid_reset_stim: waits until the DUT enters an active job (coprocessor/DMA busy) and
//     asserts an asynchronous mid-operation reset pulse, then lets the system reboot cleanly
//     (SYS-10, COP-09).

class top_gpio_ext_stim extends uvm_object;

  `uvm_object_utils(top_gpio_ext_stim)

  // Patterns driven onto gpio_i for each step index signalled in gpio_o[7:0].
  static const bit [31:0] Patterns[12] = '{
    32'h0000_0000,
    32'hFFFF_FFFF,
    32'hA5A5_5A5A,
    32'h5A5A_A5A5,
    32'h0000_0001,
    32'h8000_0000,
    32'h0123_4567,
    32'h89AB_CDEF,
    32'hF0F0_0F0F,
    32'h0F0F_F0F0,
    32'hDEAD_BEEF,
    32'hCAFE_BABE
  };

  function new(string name = "top_gpio_ext_stim");
    super.new(name);
  endfunction

  // Runs concurrently with wait_end(): whenever software updates gpio_o[7:0] = step + 1 (with
  // bit 31 low), drives Patterns[step] onto gpio_i after a small randomized sub-cycle offset.
  task run(virtual top_tb_if tb_vif);
    int unsigned last_tag = 0;
    tb_vif.gpio_drive = 1'b1;
    tb_vif.gpio_value = 32'h1357_9BDF;
    forever begin
      @(tb_vif.cb);
      if (tb_vif.cb.rst_n !== 1'b1) begin
        last_tag = 0;
        continue;
      end
      if (tb_vif.cb.gpio_o[31] === 1'b1) break;
      if (tb_vif.cb.gpio_o[7:0] != last_tag && tb_vif.cb.gpio_o[7:0] >= 1 &&
          tb_vif.cb.gpio_o[7:0] <= $size(Patterns)) begin
        int unsigned tag = tb_vif.cb.gpio_o[7:0];
        last_tag = tag;
        // Inject an asynchronous change off the clock edge to stress the 2-FF synchronizer.
        tb_vif.delay_ns($urandom_range(1, 7));
        tb_vif.gpio_value = Patterns[tag - 1];
      end
    end
  endtask

endclass

class top_mid_reset_stim extends uvm_object;

  int unsigned delay_cycles = 25;
  int unsigned pulse_cycles = 8;
  bit          triggered    = 1'b0;

  `uvm_object_utils(top_mid_reset_stim)

  function new(string name = "top_mid_reset_stim");
    super.new(name);
  endfunction

  // Waits for either coproc or DMA to go busy (or gpio_o[0] == 1 at gate level), delays by
  // delay_cycles to hit load/drain/output phases, then asserts an asynchronous reset pulse.
  task run(virtual top_tb_if tb_vif, bit gls);
    triggered = 1'b0;
    forever begin
      @(tb_vif.cb);
      if (tb_vif.cb.rst_n !== 1'b1) continue;
      if (tb_vif.cb.gpio_o[31] === 1'b1) return;
      if ((!gls && (tb_vif.cb.cop_busy || tb_vif.cb.dma_busy != 3'b000)) ||
          (gls  && tb_vif.cb.gpio_o[0] === 1'b1)) begin
        break;
      end
    end
    repeat (delay_cycles) @(posedge tb_vif.clk);
    // Assert asynchronously off the clock edge to verify async assertion + sync release.
    tb_vif.delay_ns($urandom_range(1, 7));
    `uvm_info("RST_STIM", $sformatf("Asserting mid-job asynchronous reset after %0d busy cycles",
                                    delay_cycles), UVM_LOW)
    triggered = 1'b1;
    tb_vif.reset(pulse_cycles);
  endtask

endclass
