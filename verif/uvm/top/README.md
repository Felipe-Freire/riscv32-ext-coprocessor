# UVM environment: SoC

DUT: [`soc_top`](../../../rtl/top/README.md), running a program of [`sw/tests`](../../../sw/README.md)
built with `PLATFORM=soc`. The core is the stimulus: the test loads the program and its data
through the backdoor, releases reset and waits for the end on the GPIO. Every agent is passive;
the environment watches the internal ports and checks the data flow between the blocks.

![soc_top verification environment](../../../docs/figures/verification-envs-soc_verif_env.svg)

One row per observed port: the passive agent, the scoreboard and the model it is checked against
([verification plan](../../../docs/verif/verification-plan.md), figure 2c; source
[`verification-envs.drawio`](../../../docs/diagram/verification-envs.drawio), page `soc_verif_env`).

## Parts

| Part | Contents |
|---|---|
| Agents | [`obi_agent`](../agents/obi_agent/) (core data port, D-TCM port), [`axi_agent`](../agents/axi_agent/) (core bridge and DMA on the data crossbar, both L2 banks), [`axil_agent`](../agents/axil_agent/) (the four peripheral ports), [`axis_agent`](../agents/axis_agent/) (A, B, C streams), all passive. The protocol of each port is asserted in its interface |
| `top_fetch_monitor` | Every fetch against the Boot ROM words and the I-TCM image, or `err` outside them (BUS-05, BUS-06); [`fetch_sva`](../../assertions/fetch_sva.sv) checks the holding |
| `top_route_scoreboard` | Each core access at the port its address decodes to (D-TCM, L2 through the bridge, one of the peripherals), unchanged, and the core gets that port's answer; `err` for DECERR, SLVERR and unmapped addresses (BUS-01 to BUS-04). Coverage `cg_bus` |
| `top_mem_scoreboard` | D-TCM and L2 against a byte shadow started from the images: each write updates it, each read is checked; at the end the whole contents are read through the backdoor and compared (BUS-06) |
| `coproc_scoreboard` | From [`verif/uvm/coproc`](../coproc/README.md), unchanged: the coprocessor port and the A, B and C streams against the C++ model, word by word (COP-03 at system level). Coverage `coproc_coverage` |
| Register model | `top_reg_block`: timer, DMA, GPIO, updated by `uvm_reg_predictor` from the AXI4-Lite monitors; every read of a non-volatile field is checked |
| `top_irq_if`, `top_irq_monitor` | An interrupt is taken only for a line that was high and within 64 cycles of being pending and enabled (assertions); counts per line; coverage `cg_irq` |
| `top_cosim` | The core in lock-step with Spike (SYS-06) through [`spike_cosim_pkg`](../../models/riscv/spike_cosim_pkg.sv): one record per commit from `top_retire_if` (WB stage, exceptions in MEM, interrupts taken). Boot ROM, I-TCM, D-TCM modeled by Spike; L2 and the control window take the DUT's load data (MMIO, DMA). Spike takes an interrupt only when the core does |
| `top_coverage` | `cg_sys` of the plan: program, polling or interrupt, watchdog fired, L2 used during a job |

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
| `soc_faults_test` | BUS-01, BUS-03 | `soc_faults` | Every fault of the map: fetch, load, store, DECERR, SLVERR |
| `soc_timer_test` | TMR-01, TMR-02 | `soc_timer` | Counting, 64-bit read, MTIP, the interrupt, no spurious trigger |
| `soc_gpio_test` | GPIO | `soc_gpio` | Loopback, byte lanes, SLVERR |
| `soc_program_test` | G7 | any (`sum`) | A program of `sw/tests` from boot to the end |

The co-simulation runs in every test unless `+NO_COSIM`.

## Running

```bash
make sim UVM=top TEST=soc_matmul_irq_test SEED=random PLUSARGS="+MAX_DIM=88 +JOBS=3"
make sim UVM=top TEST=soc_program_test PROG=crc32
make regress BLOCK=top              # TIER=smoke (default), nightly, gls
```

[`top.mk`](top.mk) picks the program of each test (`PROG=` overrides it for `soc_program_test`
and `soc_cosim_test`), and `sim.mk` builds it with `PLATFORM=soc` and passes
`+PROG=build/sw/soc/<name>`. It also builds the Spike co-simulation library
(`build/cosim/libspike_cosim.so`, from `verif/models/riscv` and the Spike of `make riscv-tools`)
and loads it with `-sv_lib`. Spike links the Boost and ICU of `.venv/eda`, which need a newer
`libstdc++` than the simulator's, so the run preloads the env's (backward compatible).

Plusargs: `+MAX_CYCLES=<n>` (default 20 M), `+NO_COSIM`, `+ACC_PERIOD=<ns>` (default random,
4 to 20 ns, with a random phase), `+EXPECT_CODE=<hex>`.

---
[← Back to verification](../../README.md)
