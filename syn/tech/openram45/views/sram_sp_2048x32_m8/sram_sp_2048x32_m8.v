// OpenRAM SRAM model
// Words: 2048
// Word size: 32
// Write size: 8

module sram_sp_2048x32_m8(
`ifdef USE_POWER_PINS
    vdd,
    gnd,
`endif
// Port 0: RW
    clk0,csb0,web0,wmask0,addr0,din0,dout0
  );

  parameter NUM_WMASKS = 4 ;
  parameter DATA_WIDTH = 32 ;
  parameter ADDR_WIDTH = 11 ;
  parameter RAM_DEPTH = 1 << ADDR_WIDTH;
  // Extra behavioral read delay beyond the specify block (0: clk0 -> dout0 comes from the
  // specify block below, matching the Liberty model and overridden by SDF back-annotation).
  parameter DELAY = 0 ;
  parameter VERBOSE = 0 ; //Set to 0 to only display warnings
  parameter T_HOLD = 1 ; //Delay to hold dout value after posedge. Value is arbitrary

`ifdef USE_POWER_PINS
    inout vdd;
    inout gnd;
`endif
  input  clk0; // clock
  input   csb0; // active low chip select
  input  web0; // active low write control
  input [ADDR_WIDTH-1:0]  addr0;
  input [NUM_WMASKS-1:0]   wmask0; // write mask
  input [DATA_WIDTH-1:0]  din0;
  output [DATA_WIDTH-1:0] dout0;

  reg [DATA_WIDTH-1:0]    mem [0:RAM_DEPTH-1];

  reg  csb0_reg;
  reg  web0_reg;
  reg [NUM_WMASKS-1:0]   wmask0_reg;
  reg [ADDR_WIDTH-1:0]  addr0_reg;
  reg [DATA_WIDTH-1:0]  din0_reg;
  reg [DATA_WIDTH-1:0]  dout0_int;
  reg                   NOTIFIER;

  assign dout0 = dout0_int;

  // All inputs are registers
  always @(posedge clk0)
  begin
    csb0_reg = csb0;
    web0_reg = web0;
    wmask0_reg = wmask0;
    addr0_reg = addr0;
    din0_reg = din0;
    #(T_HOLD) dout0_int = 32'bx;
    if ( !csb0_reg && web0_reg && VERBOSE )
      $display($time," Reading %m addr0=%b dout0=%b",addr0_reg,mem[addr0_reg]);
    if ( !csb0_reg && !web0_reg && VERBOSE )
      $display($time," Writing %m addr0=%b din0=%b wmask0=%b",addr0_reg,din0_reg,wmask0_reg);
  end


  // Memory Write Block Port 0
  // Write Operation : When web0 = 0, csb0 = 0
  always @ (negedge clk0)
  begin : MEM_WRITE0
    if ( !csb0_reg && !web0_reg ) begin
        if (wmask0_reg[0])
                mem[addr0_reg][7:0] = din0_reg[7:0];
        if (wmask0_reg[1])
                mem[addr0_reg][15:8] = din0_reg[15:8];
        if (wmask0_reg[2])
                mem[addr0_reg][23:16] = din0_reg[23:16];
        if (wmask0_reg[3])
                mem[addr0_reg][31:24] = din0_reg[31:24];
    end
  end

  // Memory Read Block Port 0
  // Read Operation : When web0 = 1, csb0 = 0
  always @ (negedge clk0)
  begin : MEM_READ0
    if (!csb0_reg && web0_reg) begin
      if (DELAY > 0)
        dout0_int <= #(DELAY) mem[addr0_reg];
      else
        dout0_int <= mem[addr0_reg];
    end
  end

`ifndef VERILATOR
  specify
    // Falling-edge read delay from sram_sp_2048x32_m8_TT_1p1V_25C.lib (overridden by SDF).
    (negedge clk0 => (dout0[0]  : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[1]  : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[2]  : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[3]  : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[4]  : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[5]  : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[6]  : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[7]  : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[8]  : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[9]  : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[10] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[11] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[12] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[13] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[14] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[15] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[16] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[17] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[18] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[19] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[20] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[21] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[22] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[23] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[24] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[25] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[26] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[27] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[28] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[29] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[30] : 1'b0)) = (0.362, 0.362);
    (negedge clk0 => (dout0[31] : 1'b0)) = (0.362, 0.362);
`ifdef GLS
    // Input setup/hold and clock pulse-width checks (enabled for SDF gate-level runs;
    // RTL simulations update flop outputs with zero-delay NBAs directly on posedge clk0).
    $setuphold(posedge clk0, negedge din0[0],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[0],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[1],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[1],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[2],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[2],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[3],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[3],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[4],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[4],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[5],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[5],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[6],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[6],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[7],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[7],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[8],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[8],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[9],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[9],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[10], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[10], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[11], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[11], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[12], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[12], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[13], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[13], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[14], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[14], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[15], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[15], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[16], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[16], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[17], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[17], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[18], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[18], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[19], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[19], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[20], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[20], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[21], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[21], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[22], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[22], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[23], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[23], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[24], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[24], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[25], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[25], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[26], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[26], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[27], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[27], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[28], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[28], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[29], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[29], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[30], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[30], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge din0[31], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge din0[31], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge addr0[0],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge addr0[0],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge addr0[1],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge addr0[1],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge addr0[2],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge addr0[2],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge addr0[3],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge addr0[3],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge addr0[4],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge addr0[4],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge addr0[5],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge addr0[5],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge addr0[6],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge addr0[6],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge addr0[7],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge addr0[7],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge addr0[8],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge addr0[8],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge addr0[9],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge addr0[9],  0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge addr0[10], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge addr0[10], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge wmask0[0], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge wmask0[0], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge wmask0[1], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge wmask0[1], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge wmask0[2], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge wmask0[2], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge wmask0[3], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge wmask0[3], 0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge csb0,      0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge csb0,      0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, negedge web0,      0.009, 0.001, NOTIFIER);
    $setuphold(posedge clk0, posedge web0,      0.009, 0.001, NOTIFIER);
    $width(posedge clk0, 0.6715, 0, NOTIFIER);
    $width(negedge clk0, 0.6715, 0, NOTIFIER);
`endif
  endspecify
`endif

endmodule
