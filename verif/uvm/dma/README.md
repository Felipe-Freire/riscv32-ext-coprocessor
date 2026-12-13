# UVM environment: DMA

DUT: `dma_top` (`dma_regs`, `dma_addr_gen`, `dma_rd_ch` × 2, `dma_wr_ch` and the round-robin AXI4 read arbiter).

![dma_top verification environment](../../../docs/figures/verification-envs-dma_verif_env.svg)

Source: [`verification-envs.drawio`](../../../docs/diagram/verification-envs.drawio), page `dma_verif_env`.

| Part | Contents |
|---|---|
| Agents | [`axil_agent`](../agents/axil_agent/) (AXI4-Lite master + register adapter), [`axi_agent`](../agents/axi_agent/) in active subordinate mode (`axi_slave_driver`: sparse 128-bit L2 memory model, range check → `DECERR`, multi-outstanding reads with optional `RID` beat interleaving, per-ID `SLVERR`/`DECERR` injection, randomized backpressure), [`axis_agent`](../agents/axis_agent/) (A and B 64-bit slaves with backpressure, C 128-bit master with gaps) |
| Register model | `env/dma_reg_block.svh`: 3 channels × 8 registers with byte-granular fields (`dma_byte_reg`) and BUSY-aware `dma_reg_predictor` |
| Predictor / job | `env/dma_job.svh`: constrained-random 3D descriptor and golden `predict_bursts()` matching 4 KiB boundary splitting and `MAX_BURST_BEATS` (16) |
| Scoreboard | `env/dma_scoreboard.svh`: cycle-accurate AXI4-Lite shadow (`wr_fire`/`ar_fire`), zero-length `BUSY` check, exact 3D AXI4 burst matching, bit-exact 128→64 unpacking (including odd 8-byte rows), C-stream → W-beat bit-exact checking, excess C-beat detection, error abort cleanup, `irq_o` tracking, reset-aware and GLS-compatible |
| Coverage | `env/dma_coverage.svh`: 19 covergroups (322 bins) across registers, `WSTRB`, `SLVERR`, `BUSY` writes, W1C/race, 3D descriptors, AXI4 bursts/4 KiB splits/error positions, AR arbitration, `RID` interleaving, stream stalls/gaps, FIFO occupancy/ops, odd-row pops, IRQ control/events, recovery lifecycle, reset FSM states, and matmul tiling |
| Assertions | `tb/dma_sva.sv` (49 bound properties on `dma_regs`, `dma_addr_gen`, `dma_rd_ch`, `dma_wr_ch`, `dma_top`, RTL-only) plus protocol assertions in `axil_if`, `axi_if` and `axis_if` (21 properties) |
| Coverage config | `dma.ccf` (code coverage on `dma_*` RTL modules only, `-all_parameters` enabled) |

## Tests

| Test | Plan | What it does |
|---|---|---|
| `dma_regs_test` | T19: DMA-01, DMA-06 | RAL reset readback, 32-bit toggles, all 12 `WSTRB` bins, unaligned `addr[1:0]`, `SLVERR` (`ch=3` and `≥0x80`), writes ignored while `BUSY` on all 7 registers × 3 channels, W1C masks (`00..11`), `START` clearing stale `DONE`/`ERR`, dynamic `IRQ_EN` toggle while pending, same-cycle hardware `DONE`/`ERR` vs W1C race |
| `dma_zero_len_test` | T19b: DMA-08 | `LEN=0`, `CNT1=0`, `CNT2=0` and all-zero starts × `IRQ_EN={0,1}` on Ch0–Ch2: immediate `DONE` with `BUSY=0`, zero AXI4/stream traffic, W1C clear and follow-up real transfer |
| `dma_addr_4k_test` | T20: DMA-02, DMA-03 | 1D/2D/3D descriptors, burst lengths (`1, 2..8, 9..15, 16`), `LEN` up to 1280 B, odd 8-byte read rows, `STRIDE1` relations (`0, ==len, >len, <len`), `STRIDE2` (`0, >0`), unaligned `addr[3:0]` masking, exact 4 KiB splits (`rem_to_4k` = `1, 2..7, 8..15`), and high-bit address/stride toggle sweep |
| `dma_streams_test` | T21: DMA-04, DMA-08, DMA-10 | 128→64 low-half-first unpacking, odd 8-byte rows (`8, 24, 40, 264` B), A/B backpressure filling read FIFOs to 16 + `push+pop`, slow AXI4 writes filling Ch2 FIFO to 16 + C stalls, sparse C gaps, and back-to-back C stream bounding (early next-job beats during `WrWaitB`) |
| `dma_arb_concurrent_test` | T21b: DMA-03, DMA-10 | Simultaneous dual-read AR contention under stalls (`ar_prio_q` 0/1, `ar_lock_q`), interleaved `RID` R beats, read+write, and all-3-channel concurrent traffic with multi-channel IRQ clearing |
| `dma_err_test` | T22: DMA-05, DMA-06 | `SLVERR` and `DECERR` (injected & unmapped) on Ch0–Ch2 × `IRQ_EN={0,1}`, all read error beat positions (single, first, mid, last, all), multi-burst abort, stalled-stream read error (`tvalid` hold compliance), 3-channel error isolation, and recovery after both `SLVERR` and `DECERR` |
| `dma_matmul_pattern_test` | T23b: DMA-07 | Exact `sw/common/coproc.h` matrix-tiling descriptors: single tile (`8×8×16`), row (`8×24×16`), column (`24×8×16`), grids (`16×24×16` across 4 KiB, `24×24×32`), and odd `K` (`1, 3, 5`) |
| `dma_rand_test` | T23c: DMA-01 to DMA-10 | `+JOBS=<n>` (default 25) randomized 1/2/3-channel concurrent 3D transfers with stalls, `RID` interleaving, `BUSY` writes, error injection/recovery, and optional zero-length descriptors (`+RAND_ZERO=1`) |
| `dma_reset_test` | T23d: DMA-09 | Targeted off-edge async resets in every active FSM state (`RdReqAr`, `RdWaitR`, `RdDrain`, `WrWaitDat`, `WrReqAw`, `WrSendW`, `WrWaitB`, `AddrRun`) plus `+JOBS=<n>` (default 6) random mid-run resets, each verified with clean 3-channel recovery |

## Run

```bash
make sim UVM=dma TEST=dma_regs_test
make sim UVM=dma TEST=dma_rand_test SEED=random PLUSARGS="+JOBS=60 +RAND_ZERO=1" COV=1
make regress BLOCK=dma TIER=unit JOBS=4
make regress BLOCK=dma TIER=smoke JOBS=4
make regress BLOCK=dma TIER=uvm COV=1 JOBS=4   # -> build/cov/xrun/dma/uvm/
make regress BLOCK=dma TIER=gls JOBS=4         # after: make syn BLOCK=dma CORNER=slow
make cov-report BLOCK=dma TIER=uvm
```

## Coverage (`dma/uvm`, `COV=1`, no `.vRefine`)

- **Block:** `99.72%` (`361/362` — remaining item: unreachable `default: rd_data = '0;` at `dma_regs.sv:195`)
- **Branch:** `99.67%` (`303/304`)
- **Expression:** `100.00%` (`50/50`)
- **FSM (states & transitions):** `100.00%` (`71/71`)
- **Toggle:** `82.47%` (`4621/5603`; `90.5–92.8%` on `dma_top`/`dma_regs`/`dma_rd_ch`/`dma_wr_ch`)
- **Assertions:** `100.00%` (`49/49` DMA SVAs; `67/70` = `95.71%` incl. bus interfaces — remaining 3: `axil.ar_hold`, `axi.r_hold`, `axi.b_hold`), 0 failures
- **Functional:** `100.00%` (`322/322` bins across 19 covergroups)

---
[← Back to verification](../../README.md)
