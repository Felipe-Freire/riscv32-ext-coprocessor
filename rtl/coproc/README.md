# Matrix multiplication coprocessor

An 8×8 output-stationary systolic array that computes `C = A·B` from signed int8 inputs into int32
results (wrap-around, no saturation). `M` and `N` must be multiples of 8 (`K` ranges from `1` to
`65535`). Each processing element adds `a·b` to its accumulator and passes `a` east and `b` south
through registers, so the critical path is one int8 multiply plus one int32 add.

The array (`coproc_core`) runs on its own asynchronous clock (`clk_acc_i`). The asynchronous stream
FIFOs (`cdc_fifo_gray`), the two-phase start/done handshakes (`cdc_2phase`), the reset synchronizer
(`prim_rst_sync`) and the AXI4-Lite register file (`coproc_regs`) live inside `coproc_top`, so all
external ports except `clk_acc_i` are in the system clock domain (`clk_i`).

## Operation

After `START`, the array computes the 8×8 tiles of C in row-major tile order: (0,0), (0,1), …,
(M/8−1, N/8−1). For each tile it takes K beats from the A stream and K beats from the B stream,
one of each per step, then sends the tile's 16 beats on the C stream. It stalls while an input
FIFO is empty or the C FIFO is full. `DONE` is set after the last C beat.

## Modules

| Module | Function |
|---|---|
| `coproc_pkg` | Datapath types (`data_t` int8, `acc_t` int32) and the array size `ARRAY_DIM` |
| `coproc_mac` | `acc = acc + a*b`, one accumulator, cleared at the first step of a tile |
| `coproc_pe` | Processing element: a `coproc_mac` plus the registers that pass `a` east and `b` south |
| `coproc_demux` | One-hot fan-out, used to load one edge of the array per cycle from a single port |
| `coproc_pe_array` | `Dim x Dim` PEs with the `clr` pulse pipelined along the same diagonal as the operands |
| `coproc_skew` | Delay line per array edge: lane `l` is delayed by `l` steps, which skews a stream beat into the diagonal the array expects |
| `coproc_core` | Array-domain (`clk_acc_i`) datapath: the two skew units, the PE array, the tile sequencer and the C beat mux |
| `coproc_regs` | System-domain (`clk_i`) 32-bit AXI4-Lite register file (`CTRL`, `STATUS`, `DIM_M/N/K`, `WSTRB`, `BUSY` protection, `SLVERR`) |
| `coproc_top` | Block top instantiated in `soc_top`: connects `coproc_regs` to `coproc_core` across `clk_i` ↔ `clk_acc_i` via `cdc_2phase`, `cdc_fifo_gray` and `prim_rst_sync` |

`coproc_pe_array` computes one tile from already-skewed edge streams: `a_i[r]` carries `A[r][k]`
at step `k+r` and `b_i[c]` carries `B[k][c]` at step `k+c`, and a tile is `K` steps of data plus
`2*(Dim-1)` drain steps. `coproc_skew` produces that skew from a stream beat, so `coproc_core`
feeds beat `k` of a tile in at step `k` and then runs the drain steps, which also flush the delay
lines before the next tile. `coproc_demux` is unused by `coproc_core`, which loads a whole array edge per beat.

### Block top

`coproc_top` is the module `soc_top` instantiates (parameters: `Dim` default `ARRAY_DIM`,
`CDataWidth` default `128`, `RegAddrWidth` default `12`, `FifoLogDepth` default `3` = 8-beat
async FIFOs). Inside it, `coproc_core`'s sequencer walks the tiles of C in row-major tile order and,
per tile, runs four phases:

| Phase | Steps | Array | Streams |
|---|---|---|---|
| Load | `K` | `en` on a step, `clr` on the first | One A and one B beat per step, taken together |
| Drain | `2*(Dim-1)` | `en`, zeros on both edges | — |
| Out | `Dim*Dim*32 / 128` = 16 | Held | One C beat per accepted handshake |
| Next | — | — | Back to Load, or `DONE` after the last tile |

A step happens only when both input streams have a beat, so an empty A or B stream stalls the
array, and a tile is held in the accumulators until the C stream has taken all of its beats.
Because each tile takes `K` beats from each stream, the A panel of a tile row is streamed again
for every tile column: that is the DMA's A descriptor, not state inside this block.

`coproc_regs` accepts `DIM_M` and `DIM_N` in elements and `coproc_top` forwards the tile counts `M/Dim` and `N/Dim` (along with `DIM_K`) across `cdc_2phase` to `coproc_core`.

## Matrix layout

The matrices are stored in the order the array consumes them:

| Matrix | Stored as | Byte offset in its buffer |
|---|---|---|
| A (M×K, int8) | M/8 panels of 8 rows, each panel column-major | `A[8i+r][k]` → `8K·i + 8k + r` |
| B (K×N, int8) | N/8 panels of 8 columns, each panel row-major | `B[k][8j+c]` → `8K·j + 8k + c` |
| C (M×N, int32) | 8×8 tiles in row-major tile order, each tile row-major | `C[8i+r][8j+c]` → `256·(i·N/8 + j) + 4·(8r + c)` |

One A beat holds `A[8i..8i+7][k]`, one B beat holds `B[k][8j..8j+7]` and two C beats hold one row
of a tile. Buffer addresses: [SoC memory map](../top/README.md#matrix-buffers-in-l2).

## Registers

Base `0x4000_2000`:

| Offset | Name | Access | Description |
|---|---|---|---|
| `0x00` | `CTRL` | RW | Bit 0 `START` (write 1 to start, reads 0) |
| `0x04` | `STATUS` | RO / W1C | Bit 0 `BUSY` (RO), bit 1 `DONE` (W1C) |
| `0x08` | `DIM_M` | RW | Rows of A and C |
| `0x0C` | `DIM_N` | RW | Columns of B and C |
| `0x10` | `DIM_K` | RW | Columns of A, rows of B |

Writes to `DIM_*` while `BUSY` is set are ignored. The coprocessor has no interrupt: software waits
for DMA channel 2, which finishes after the last C beat is in L2.

## Ports

Ports of `coproc_top` (all in `clk_i` except `clk_acc_i`):

| Port | Dir | Description |
|---|---|---|
| `clk_i`, `rst_ni` | in | System clock and active-low async reset (synchronized internally to `clk_acc_i` via `prim_rst_sync`) |
| `clk_acc_i` | in | Systolic-array clock domain (asynchronous to `clk_i`; may also be tied to `clk_i`) |
| `s_axil_aw*`, `s_axil_w*`, `s_axil_b*`, `s_axil_ar*`, `s_axil_r*` | in / out | 32-bit AXI4-Lite slave (`RegAddrWidth` = 12) for `CTRL`, `STATUS`, `DIM_M/N/K` |
| `a_tdata_i[63:0]`, `a_tvalid_i`, `a_tready_o` | in, in, out | A stream (DMA channel 0, buffered by `cdc_fifo_gray`) |
| `b_tdata_i[63:0]`, `b_tvalid_i`, `b_tready_o` | in, in, out | B stream (DMA channel 1, buffered by `cdc_fifo_gray`) |
| `c_tdata_o[127:0]`, `c_tvalid_o`, `c_tready_i` | out, out, in | C stream (to DMA channel 2, buffered by `cdc_fifo_gray`) |

## Physical configurations

`Dim` sets the array size. The block is written for any power of two from 2 (`DIM_M` and `DIM_N`
are then multiples of `Dim`), and `CDataWidth` must divide a tile row of `Dim` × 32 bits; the
A and B streams are `Dim` × 8 bits wide. The SoC uses `Dim` = 8, whose 64-bit streams match the DMA.
Three configurations are synthesized with the SoC's 128-bit C stream (`make syn BLOCK=coproc
PARAMS="Dim=<n> CDataWidth=128" SYN_TAG=dim<n>`, FreePDK45 `slow`, 10 ns):

| `Dim` | PEs (MAC per cycle) | Area (µm²) | Cells | Flip-flops | Slack | f<sub>max</sub> of the array (`slow`) |
|---|---|---|---|---|---|---|
| 4 | 16 | 40 641 | 10 944 | 3 079 | +1.939 ns | about 380 MHz |
| 8 (SoC) | 64 | 109 938 | 32 538 | 6 316 | +1.929 ns | about 390 MHz |
| 16 | 256 | 378 310 | 116 773 | 18 169 | +1.911 ns | at least 333 MHz (closes 3 ns) |

The critical path stays inside one PE (operand register, int8 multiply, int32 accumulate), so a
larger array costs area and power, not speed. All three pass `tb_coproc_top` (below). Reports,
STA at both corners and the runs at tighter array clocks:
[`docs/reports/coproc-array`](../../docs/reports/coproc-array/README.md).

## Verification

Unit testbenches (`tb_coproc_pe_array`, `tb_coproc_top`, the latter on 2×2, 4×4, 8×8 and 16×16 arrays) live in [`verif/unit/coproc/`](../../verif/unit/coproc/)
and the UVM environment in [`verif/uvm/coproc/`](../../verif/uvm/coproc/README.md) (`make regress BLOCK=coproc TIER=unit|uvm|gls|smoke`).

---
[← Back to RTL](../README.md)
