// Descriptor and golden 3D burst predictor for one DMA channel transfer.
// Computes the exact AXI4 INCR burst list for ADDR + p*STRIDE2 + r*STRIDE1 with 4 KiB boundary
// splitting and MaxBurstBeats (16) limit, matching rtl/dma/dma_addr_gen.sv.

typedef struct {
  bit [31:0] addr;
  bit [7:0]  len;           // AXI4 ARLEN / AWLEN (beats - 1)
  bit        last;          // last burst of the 3D job
  bit        end_of_row;    // last burst of the current row
  bit        split_4k;      // truncated by a 4 KiB boundary (more beats follow in this row)
  int        rem_to_4k;     // beats from addr to next 4 KiB boundary (1..256)
} dma_exp_burst_t;

typedef enum int {
  DmaSimulSingle = 0,
  DmaSimulDualRd = 1,
  DmaSimulRdWr   = 2,
  DmaSimulAll3   = 3
} dma_simul_e;

class dma_job extends uvm_sequence_item;

  rand int unsigned ch;       // 0=A, 1=B, 2=C
  rand bit [31:0]   addr;
  rand bit [31:0]   len;      // bytes per row (multiple of 16; Ch0/Ch1 also support odd multiple of 8)
  rand bit [31:0]   cnt1;     // rows per plane
  rand bit [31:0]   stride1;  // bytes between rows (multiple of 16)
  rand bit [31:0]   cnt2;     // planes
  rand bit [31:0]   stride2;  // bytes between planes (multiple of 16)
  rand bit          irq_en;
  rand bit          allow_odd8;

  // Address window for constrained-random generation (soft defaults = 64 KiB L2).
  bit [31:0] win_base = 32'h2000_0000;
  bit [31:0] win_size = 32'h0001_0000;

  constraint c_ch {
    ch inside {0, 1, 2};
  }

  constraint c_default_valid {
    soft allow_odd8 == (ch != 2);
    soft addr[3:0]  == 4'b0;
    soft stride1[3:0] == 4'b0;
    soft stride2[3:0] == 4'b0;
    if (allow_odd8 && ch != 2) {
      soft len[2:0] == 3'b0;
    } else {
      soft len[3:0] == 4'b0;
    }
    soft len inside {
      8, 16, 24, 32, 48, 64, 80, 128, 192, 240, 256, 272, 384, 512, 768, 1024, 1280
    };
    soft cnt1 dist {1 := 30, [2:4] := 45, [5:8] := 25};
    soft cnt2 dist {1 := 40, [2:4] := 40, [5:6] := 20};
    soft stride1 dist {0 := 25, len := 25, [16:512] := 50};
    soft stride2 dist {0 := 30, [16:2048] := 70};
  }

  constraint c_in_window {
    soft addr >= win_base;
    soft addr <  (win_base + win_size);
    soft (64'(addr) + 64'((cnt2 > 0 ? cnt2 - 1 : 0)) * 64'(stride2) +
          64'((cnt1 > 0 ? cnt1 - 1 : 0)) * 64'(stride1) +
          64'(((len + 32'd15) & ~32'd15))) <= (64'(win_base) + 64'(win_size));
    // Keep random job volume reasonable so regressions run fast.
    soft (64'(((len + 32'd15) >> 4)) * 64'(cnt1) * 64'(cnt2)) <= 64'd256;
  }

  `uvm_object_utils_begin(dma_job)
    `uvm_field_int(ch,      UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(addr,    UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(len,     UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(cnt1,    UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(stride1, UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(cnt2,    UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(stride2, UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(irq_en,  UVM_ALL_ON)
  `uvm_object_utils_end

  function new(string name = "dma_job");
    super.new(name);
  endfunction

  function bit is_zero();
    return (len == 32'd0) || (cnt1 == 32'd0) || (cnt2 == 32'd0);
  endfunction

  static function int unsigned row_beats128_of(bit [31:0] len_b);
    return (len_b[31:4]) + ((|len_b[3:0]) ? 1 : 0);
  endfunction

  static function int unsigned row_beats64_of(bit [31:0] len_b);
    return len_b[31:3];
  endfunction

  function longint unsigned total_beats128();
    if (is_zero()) return 0;
    return longint'(row_beats128_of(len)) * longint'(cnt1) * longint'(cnt2);
  endfunction

  function longint unsigned total_beats64();
    if (is_zero()) return 0;
    return longint'(row_beats64_of(len)) * longint'(cnt1) * longint'(cnt2);
  endfunction

  // Golden 3D burst predictor matching rtl/dma/dma_addr_gen.sv.
  static function void predict_bursts(
    input  bit [31:0]      addr_i,
    input  bit [31:0]      len_i,
    input  bit [31:0]      cnt1_i,
    input  bit [31:0]      stride1_i,
    input  bit [31:0]      cnt2_i,
    input  bit [31:0]      stride2_i,
    output dma_exp_burst_t bursts[$],
    output bit             any_4k_split,
    input  int unsigned    max_burst_beats = dma_pkg::MAX_BURST_BEATS
  );
    int unsigned row_beats = row_beats128_of(len_i);
    bit [31:0]   plane_addr, row_addr, cur_addr;

    bursts.delete();
    any_4k_split = 1'b0;
    if (row_beats == 0 || cnt1_i == 0 || cnt2_i == 0) return;

    plane_addr = {addr_i[31:4], 4'b0000};
    for (int unsigned p = 0; p < cnt2_i; p++) begin
      row_addr = plane_addr;
      for (int unsigned r = 0; r < cnt1_i; r++) begin
        int unsigned rem = row_beats;
        cur_addr = row_addr;
        while (rem > 0) begin
          int unsigned to_4k = 256 - cur_addr[11:4];
          int unsigned b     = rem;
          dma_exp_burst_t e;
          if (to_4k < b) b = to_4k;
          if (max_burst_beats < b) b = max_burst_beats;
          e.addr       = cur_addr;
          e.len        = b[7:0] - 8'd1;
          e.end_of_row = (rem == b);
          e.last       = e.end_of_row && (r == cnt1_i - 1) && (p == cnt2_i - 1);
          e.split_4k   = (!e.end_of_row) && (b == to_4k) && (to_4k < max_burst_beats);
          e.rem_to_4k  = to_4k;
          if (e.split_4k) any_4k_split = 1'b1;
          bursts.push_back(e);
          cur_addr += (b << 4);
          rem      -= b;
        end
        row_addr += stride1_i;
      end
      plane_addr += stride2_i;
    end
  endfunction

  function string convert2string();
    return $sformatf("ch%0d addr=0x%08h len=%0d cnt1=%0d s1=0x%0h cnt2=%0d s2=0x%0h irq=%0b",
                     ch, addr, len, cnt1, stride1, cnt2, stride2, irq_en);
  endfunction

endclass
