// The fetch path of soc_top: bus_fetch_demux with the Boot ROM and the I-TCM behind it, driven like
// the fetch port of the core, with whichever memory primitives MEM_TECH compiles.
//
// A driver requests words with the request dropping at random for runs of cycles, as when the
// pipeline stalls: sequential runs, jumps within the Boot ROM and the I-TCM, between them, and to
// addresses outside both (just past their ends, the D-TCM, the L2, the peripherals). Every cycle:
//   - one cycle after a request, the word of the Boot ROM (mem_bootrom_rom.svh) or of the I-TCM (a
//     random image loaded with bd_write), or err with 0 outside them;
//   - while the request is low, the word and err of the last request, unchanged;
// and fetch_sva, bound to the demux, checks the same contract on its own (BUS-05).
// +OPS=<n> sets the requests (default 20000).
module tb_mem_fetch;
  import soc_pkg::*;

`include "mem_bootrom_rom.svh"

  localparam time InDelay = 1ns;

  logic clk, rst_n;

  clk_rst_gen #(
    .ClkPeriod   (10ns),
    .RstClkCycles(5   )
  ) u_clk_rst (
    .clk_o (clk  ),
    .rst_no(rst_n)
  );

  logic        req = 1'b0, req_d;
  logic [31:0] addr = '0, addr_d, rdata;
  logic        err;

  assign #InDelay {req_d, addr_d} = {req, addr};

  logic [FETCH_NUM_TGT-1:0]       tgt_req;
  logic [31:0]                    tgt_addr;
  logic [FETCH_NUM_TGT-1:0][31:0] tgt_rdata;
  obi_rsp_t                       itcm_rsp;

  bus_fetch_demux u_demux (
    .clk_i        (clk      ),
    .rst_ni       (rst_n    ),
    .instr_req_i  (req_d    ),
    .instr_addr_i (addr_d   ),
    .instr_rdata_o(rdata    ),
    .instr_err_o  (err      ),
    .tgt_req_o    (tgt_req  ),
    .tgt_addr_o   (tgt_addr ),
    .tgt_rdata_i  (tgt_rdata)
  );

  mem_bootrom u_rom (
    .clk_i  (clk                       ),
    .rst_ni (rst_n                     ),
    .req_i  (tgt_req[FETCH_TGT_ROM]    ),
    .addr_i (tgt_addr                  ),
    .rdata_o(tgt_rdata[FETCH_TGT_ROM]  )
  );

  mem_tcm #(
    .SizeBytes(ITCM_SIZE),
    .HoldRdata(1'b1     )
  ) u_itcm (
    .clk_i    (clk                                                                   ),
    .rst_ni   (rst_n                                                                 ),
    .obi_req_i('{req: tgt_req[FETCH_TGT_ITCM], addr: tgt_addr, we: 1'b0, be: 4'hF, wdata: '0}),
    .obi_rsp_o(itcm_rsp                                                              )
  );

  assign tgt_rdata[FETCH_TGT_ITCM] = itcm_rsp.rdata;

  // The core samples the response at the edge: cb reads it just before the edge.
  clocking cb @(posedge clk);
    default input #1step;
    input rdata, err;
  endclocking

  int checks = 0, errors = 0;

  function automatic void check(input bit cond, input string msg);
    checks++;
    if (!cond) begin
      errors++;
      $error("%s", msg);
    end
  endfunction

  logic [31:0] itcm_image [ITCM_SIZE / 4];

  // The response one cycle after a request at addr.
  function automatic void expected(input logic [31:0] a, output logic [31:0] word, output logic e);
    if (a >= BOOT_ROM_BASE && a < BOOT_ROM_BASE + BOOT_ROM_SIZE) begin
      word = (a[11:2] < BootRomWords) ? BootRomData[a[11:2]] : 32'h0;
      e    = 1'b0;
    end else if (a >= ITCM_BASE && a < ITCM_BASE + ITCM_SIZE) begin
      word = itcm_image[(a - ITCM_BASE) / 4];
      e    = 1'b0;
    end else begin
      word = 32'h0;
      e    = 1'b1;
    end
  endfunction

  localparam logic [31:0] Outside [8] = '{
    BOOT_ROM_BASE + BOOT_ROM_SIZE, ITCM_BASE - 4, ITCM_BASE + ITCM_SIZE, DTCM_BASE, L2_BASE,
    TIMER_BASE, GPIO_BASE, 32'hFFFF_FFFC
  };

  function automatic logic [31:0] random_target();
    unique case ($urandom_range(9))
      0, 1, 2, 3: return BOOT_ROM_BASE + 4 * $urandom_range(BootRomWords + 3);
      4, 5, 6, 7: return ITCM_BASE + 4 * $urandom_range(ITCM_SIZE / 4 - 1);
      8:          return ITCM_BASE + ITCM_SIZE - 4 * $urandom_range(1, 4);
      default:    return Outside[$urandom_range(7)];
    endcase
  endfunction

  initial begin
    int          ops;
    int          fetches, stalls, faults;
    logic [31:0] exp_word, held_word;
    logic        exp_err, held_err, prev_req;

    if (!$value$plusargs("OPS=%d", ops)) ops = 20000;
    fetches = 0;
    stalls  = 0;
    faults  = 0;
    foreach (itcm_image[i]) begin
      itcm_image[i] = $urandom();
      u_itcm.bd_write(i, itcm_image[i]);
    end
    @(posedge rst_n);
    @(posedge clk);

    held_word = 'x;
    held_err  = 'x;
    prev_req  = 1'b0;
    @(cb);
    for (int i = 0; i < ops; i++) begin
      // This cycle: a request (the next word, or a jump), or a stall. It reaches the demux InDelay
      // later and is taken at the next edge.
      if ($urandom_range(99) < 20) begin
        req = 1'b0;
        stalls++;
      end else begin
        req  = 1'b1;
        addr = ($urandom_range(99) < 70) ? addr + 4 : random_target();
        fetches++;
      end
      @(cb);
      // Just before this edge: the response of the request taken at the previous one, or, after a
      // stall, the same word and err as before.
      if (prev_req) begin
        check(cb.rdata === held_word && cb.err === held_err,
              $sformatf("fetch: %h err %b, expected %h err %b", cb.rdata, cb.err, held_word, held_err));
      end else if (!$isunknown(held_err)) begin
        check(cb.rdata === held_word && cb.err === held_err,
              $sformatf("stall: %h err %b changed from %h err %b", cb.rdata, cb.err, held_word,
                        held_err));
      end
      // What the request taken at this edge answers before the next one.
      prev_req = req;
      if (req) begin
        expected(addr, exp_word, exp_err);
        held_word = exp_word;
        held_err  = exp_err;
        faults   += exp_err;
      end
    end

    $display("%0d fetches (%0d outside the map), %0d stalled cycles, %0d checks", fetches, faults,
             stalls, checks);
    if (errors != 0) $fatal(1, "%0d of %0d checks failed", errors, checks);
    $display("PASS: the fetch path answers and holds as the core expects");
    $finish;
  end

  initial begin
    #20ms;
    $fatal(1, "timeout");
  end

endmodule
