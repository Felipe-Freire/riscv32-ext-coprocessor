# UVM environment: SoC

DUT: [`soc_top`](../../../rtl/top/README.md), running a program of [`sw/tests`](../../../sw/README.md)
built with `PLATFORM=soc`. The core is the primary stimulus (loading the program and its data
through the backdoor), complemented by external pin stimulus objects in [`seq/`](seq/) (asynchronous
`gpio_i` stimulus and mid-operation asynchronous `rst_ni` pulses). All bus agents are passive; the
environment watches every internal port and checks the data flow, configuration, error handling,
interrupts, CDC and co-simulation end to end.

![soc_top verification environment](../../../docs/figures/verification-envs-soc_verif_env.svg)

One column per group of observed ports: the passive agents, the scoreboard and the model it is
checked against ([verification plan](../../../docs/verif/verification-plan.md), figure 2d; source
[`verification-envs.drawio`](../../../docs/diagram/verification-envs.drawio), page `soc_verif_env`).

## Parts

| Part | Contents |
|---|---|
| Agents | [`obi_agent`](../agents/obi_agent/) (core data port, D-TCM port), [`axi_agent`](../agents/axi_agent/) (core bridge and DMA on the data crossbar, both L2 banks), [`axil_agent`](../agents/axil_agent/) (the four peripheral ports), [`axis_agent`](../agents/axis_agent/) (A, B, C streams), all passive with protocol assertions in their interfaces and zero-outstanding checks in `check_phase` |
| `top_fetch_monitor` | Every fetch against the Boot ROM words and the I-TCM image, or `err` outside them (BUS-05, BUS-06); [`fetch_sva`](../../assertions/fetch_sva.sv) checks the holding |
| `top_route_scoreboard` | Each core access at the port its address decodes to (D-TCM, L2 through the bridge, one of the peripherals), unchanged, and the core gets that port's answer; `err` for DECERR, SLVERR and unmapped addresses (BUS-01 to BUS-04). Reset-aware. Coverage `cg_bus` |
| `top_dma_scoreboard` | Connects `dma_axi_agt`, both L2 bank monitors (filtered by master ID), `periph_agt[DMA]` and `core_axi_agt`: checks DMA→L2 routing and `DECERR` outside L2, tracks 3D config, 4 KiB splits, `BUSY` write protection and real Core×DMA bank overlap. Coverage `cg_dma_cfg`, `cg_dma_axi`, `cg_dma_ctrl`, `cg_dma_misc`, `cg_dma_slverr` |
| `top_mem_scoreboard` | D-TCM and L2 against a byte shadow started from the images: each write updates it, each read is checked; at the end the whole contents are read through the backdoor and compared (BUS-06) |
| `top_obi_coverage` | Watches the core OBI data port: grant/response latencies, `we × err`, all byte-enable patterns, and L2 128-bit lane coverage (`cg_obi`, `cg_obi_l2_lanes`) |
| `top_gpio_monitor` | Watches the GPIO AXI4-Lite port together with external pins (`gpio_o`, `gpio_i`): checks pin updates, WSTRB, and SLVERR preservation. Coverage `cg_gpio`, `cg_gpio_strb` |
| `coproc_scoreboard` | From [`verif/uvm/coproc`](../coproc/README.md), unchanged: the coprocessor port and the A, B and C streams against the C++ model, word by word (COP-03 at system level). Coverage `coproc_coverage` (`cg_cop_cfg`, `cg_cop_flow`) |
| Register model | `top_reg_block`: timer, DMA (byte-granular fields), GPIO, updated by `top_reg_predictor` (BUSY-aware for DMA write-protection) from the AXI4-Lite monitors; every read of a non-volatile field is checked; reset-aware |
| `top_irq_if`, `top_irq_monitor` | Assertions: interrupt taken only for a high line, within 64 cycles, `MEI > MTI` priority when both pending, no X; counts per line; coverage `cg_irq` (including masked rises per source and `MRET` re-entry) |
| [`soc_top_sva`](../../assertions/soc_top_sva.sv) | Bound to `soc_top`, `periph_timer`, `dma_regs`: no X on `gpio_o`/`irq_*` after reset, L2 banks always `OKAY`, DMA errors strictly `DECERR`, cycle-exact timer and DMA IRQ checks, plus per-channel DMA `done`/`err` mutual exclusion and `busy` clear on `done`/`err` |
| `top_cosim` | The core in lock-step with Spike (SYS-06) through [`spike_cosim_pkg`](../../models/riscv/spike_cosim_pkg.sv): one record per commit from `top_retire_if`. Reset-aware: recreates Spike from live SRAM contents after a mid-operation reset |
| `top_coverage` | `cg_sys` of the plan: program, polling/interrupt, watchdog, concurrent L2, jobs, DMA errors, mid-run reset, external GPIO, multi-dim back-to-back, simultaneous IRQs, and clock ratio profile |
| [`seq/top_ext_stim.svh`](seq/top_ext_stim.svh) | External pin stimulus objects: `top_gpio_ext_stim` (asynchronous `gpio_i` patterns) and `top_mid_reset_stim` (mid-job asynchronous `rst_ni` pulse) |
| End-of-test checks | `top_env::check_phase` verifies coprocessor FIFOs empty, coprocessor idle and DMA channels idle |

The end of a run is on the pins: `gpio_o[31]` with the code in `gpio_o[30:0]`
([test protocol](../../../rtl/top/README.md#test-protocol)), so the tests also run at gate level,
where only the pins and the test's checks remain.

## Tests

| Test | Plan | Program | What it does |
|---|---|---|---|
| `soc_boot_test` | T27: SYS-01, BUS-05 | `soc_boot` | First fetch at the reset vector, Boot ROM then I-TCM, the state the ROM leaves; `+BOOT_TRAP`: an ECALL nobody handles ends with the ROM's code `0x0BAD_000B` |
| `soc_matmul_poll_test` | T28: SYS-02 | `soc_matmul` | Random M, N, K (`+MAX_DIM`, default 32, up to 88) or `+M= +N= +K=`, data with extremes, `+JOBS=<n>` back to back; C in L2 against the test's reference |
| `soc_matmul_irq_test` | T29: SYS-03, DMA-06, CORE-20 | `soc_matmul` | The same, waiting for the DMA interrupt: one per job |
| `soc_watchdog_test` | T30: SYS-04, TMR-02 | `soc_watchdog` | A job stalled on purpose, caught by the timer, recovered, then a correct job |
| `soc_concurrent_test` | T31: SYS-05, BUS-04 | `soc_concurrent` | The core writes and reads both banks during a job, polling or interrupt at random |
| `soc_cosim_test` | T32: SYS-06 | any (`soc_timer`) | Requires the co-simulation and at least 100 commits compared |
| `soc_faults_test` | T34: BUS-01, BUS-03 | `soc_faults` | Every fault of the map: fetch, load, store, DECERR, SLVERR |
| `soc_timer_test` | T35: TMR-01, TMR-02 | `soc_timer` | Counting, 64-bit read, MTIP, the interrupt, no spurious trigger |
| `soc_gpio_test` | T35: GPIO-01..03 | `soc_gpio` | Loopback, byte lanes, SLVERR |
| `soc_dma_err_test` | T36: SYS-09, DMA-05, DMA-06 | `soc_dma_err` | DMA `DECERR` on Ch0, Ch1, Ch2 (polled & interrupt), simultaneous Ch0+Ch1 IRQ hold, and clean matmul recovery |
| `soc_dma_3d_test` | T37: SYS-13, DMA-01..03, DMA-06 | `soc_dma_3d` | `IRQ_EN` on Ch0/Ch1, 4 KiB boundary splits on all 3 channels, 3D strides/counts, `BUSY` write protection, partial WSTRB (incl. upper CTRL byte) and DMA `SLVERR` |
| `soc_dma_zero_len_test` | T37b: SYS-13, DMA-01..02, DMA-08 | `soc_dma_zero_len` | Zero-length / zero-count DMA starts (`LEN=0`, `CNT1=0`, `CNT2=0`) on Ch0/Ch1/Ch2, verifying immediate `DONE` and `BUSY` clear without bus transactions |
| `soc_bus_stress_test` | T38: SYS-13, BUS-01..03, COP-01 | `soc_bus_stress` | 1/2/4-byte accesses on D-TCM, all 4 L2 lanes of both banks and all 4 peripherals, `SLVERR` R/W on all 4 peripherals, and direct back-to-back target transitions (`L2 <-> Periph`, `Periph <-> Periph`) |
| `soc_irq_stress_test` | T39: SYS-11, CORE-20..22 | `soc_irq_stress` | Unmasked/masked timer & external IRQs, in-flight L2 access blocking (`blocked=1`), simultaneous `MEIP + MTIP` priority (`MEI > MTI`), and `MRET` immediate re-entry |
| `soc_cop_stress_test` | T40: SYS-12, COP-02..08 | `soc_cop_stress` | Multi-dimension back-to-back jobs covering the full 3×3 tile grid & `K` bins (`1, 3, 4, 8..128`, `+BIG_K` → `65535`), symmetric/asymmetric early A/B before `START`, clamped zero dimensions, coprocessor regs while `BUSY`, Bank 0+1 contention |
| `soc_reset_test` | T41: SYS-10, COP-09, CORE-01 | `soc_reset` | Mid-operation async reset (`+RST_DELAY`) while core/DMA/coproc are active, clean reboot, reset state checks, post-reset matmul with Spike recreated |
| `soc_gpio_ext_test` | T42: SYS-14, GPIO-01..02 | `soc_gpio_ext` | Active asynchronous external `gpio_i` stimulus (`top_gpio_ext_stim`) verifying the 2-FF input synchronizer |
| `soc_l2_bank_stress_test` | T44: SYS-13, BUS-04 | `soc_l2_bank_stress` | Cross-bank DMA split reads (A∈Bank0, B∈Bank1 and mirror) and same-bank R/W collisions (all buffers in Bank0, then Bank1) + core contention |
| `soc_program_test` | G7 | any (`sum`) | A program of `sw/tests` from boot to the end |

The co-simulation runs in every test unless `+NO_COSIM`.

## Coverage

[`top.ccf`](top.ccf) is picked up automatically by `make sim ... COV=1` and `make regress BLOCK=top COV=1` for both `tb_top` and `tb_bus_dma_coproc`:

- Code coverage (block, branch, expression, FSM, toggle) is scoped to the in-house RTL modules of `soc_top` (excluding `vendor/` IP and testbench code), with `set_parameterized_module_coverage -all_parameters` so `dma_top`, `dma_regs`, `periph_timer` and `periph_gpio` are scored.
- Functional coverage (`per_instance=1`) scores all 14 covergroups (321 bins) and all in-house RTL/SVA/interface assertions (`vendor/` assertions remain active at runtime, excluded from IMC scoring per VP §1.3.3), reported raw with no `.vRefine` exclusion file.
- `make regress BLOCK=top TIER=uvm COV=1 JOBS=6` merges all passing runs in IMC via [`scripts/sim/cov_merge.py`](../../../scripts/sim/cov_merge.py) into `build/cov/xrun/top/uvm/` (`merged/`, `summary.txt`, `dut_summary.txt`, `functional.txt`, `uncovered.txt`, `assertions.txt`, `html/`). Measured result (with `tb_bus_dma_coproc`, **69/69 pass**, no `.vRefine`): **100.00% functional** (321/321 bins across 14 covergroups, 0 uncovered), **94.00% DUT assertions** (`47/50` in `tb_top.dut`, incl. `u_dma` `7/7`; `102/132` = `77.27%` in `tb_top`; `109/142` = `76.76%` merged with `tb_bus_dma_coproc`, **0 failures** — the 33 uncovered items are structurally unreachable write/hold checks such as read-only `u_itcm.u_ram.known_be`, 0-wait D-TCM grant holds, `CUT_SLV_AX`/`CUT_SLV_PORTS` spill-register holds and `l2_axi[*]::b_hold`), **98.21% Block** (1923/1958), **98.18% Branch** (1456/1483), **98.71% Expression** (229/232), **95.24% FSM** (80/84; `u_coproc` 13/13, `u_dma` 67/71 — all 71/71 covered at block level in [`verif/uvm/dma`](../dma/README.md)), **86.74% Toggle** (30607/35285) on `tb_top.dut`.
- Gate-level regression (`make regress BLOCK=top TIER=gls JOBS=4` on `CORNER=slow` 10 ns netlist, `+0.001 ns` slack, 0 latches): **15/15 pass** (8 `GLS=1` zero-delay + 7 `GLS=1 SDF=1` runs, incl. `soc_dma_zero_len_test`, `soc_dma_err_test` and `soc_dma_3d_test`), **0 SDF timing violations** across all 7 annotated runs.

## Running

```bash
make sim UVM=top TEST=soc_matmul_irq_test SEED=random PLUSARGS="+MAX_DIM=88 +JOBS=3"
make sim UVM=top TEST=soc_cop_stress_test PLUSARGS="+BIG_K +ACC_PERIOD=2.5" COV=1
make sim UVM=top TEST=soc_reset_test PLUSARGS="+RST_DELAY=90"
make sim UVM=top TEST=soc_program_test PROG=crc32
make regress BLOCK=top TIER=unit JOBS=4
make regress BLOCK=top TIER=smoke COV=1 JOBS=4
make regress BLOCK=top TIER=uvm COV=1 JOBS=4
make cov BLOCK=top TIER=uvm                  # IMC GUI (use GUI=0 for interactive CLI)
make cov-report BLOCK=top TIER=uvm           # text summary + uncovered functional bins
make regress BLOCK=top TIER=gls JOBS=2
```

[`top.mk`](top.mk) picks the program of each test (`PROG=` overrides it for `soc_program_test`
and `soc_cosim_test`), and `sim.mk` builds it with `PLATFORM=soc` and passes
`+PROG=build/sw/soc/<name>`. It also builds the Spike co-simulation library
(`build/cosim/libspike_cosim.so`, from `verif/models/riscv` and the Spike of `make riscv-tools`)
and loads it with `-sv_lib`. Spike links the Boost and ICU of `.venv/eda`, which need a newer
`libstdc++` than the simulator's, so the run preloads the env's (backward compatible).

Plusargs: `+MAX_CYCLES=<n>` (default 20 M), `+NO_COSIM`, `+ACC_PERIOD=<ns>` (default random,
2.5 to 40 ns — covering 1:4 to 4:1 — with a random phase), `+EXPECT_CODE=<hex>`,
`+RST_DELAY=<cycles>` (`soc_reset_test`), `+BIG_K` (`soc_cop_stress_test`). Use `TAG=<label>` in
regression lists when running the same test and seed with different `PLUSARGS`.

---
[← Back to verification](../../README.md)
