# Verification Plan — riscv32-ext-coprocessor SoC

**RV32I core, 8×8 systolic coprocessor, DMA and buses**

Antonio Martins, Carlos Eduardo, Felipe Guimarães, Vitor Cavalcante
CEPEDI — CI Digital · Digital Systems Skills Development Program

| Document | Verification Plan |
|----------|-------------------|
| Version  | 0.8 |
| Date     | 12/12/2026 |
| Baseline | Project files (`rtl/`, `verif/`, `sw/`, `syn/`) as of 12/12/2026: unified fixed-seed regressions (`core/uvm` 132/132 incl. 84 ACT4 ELFs, `coproc/uvm` 15/15, `dma/uvm` 18/18, `top/uvm` 69/69), raw IMC metrics (no `.vRefine`) |

> The figures live in [`../figures/`](../figures/) and their editable draw.io sources in [`../diagram/`](../diagram/).

## Table of contents

1. [Introduction](#1-introduction)
   1. [Project overview](#11-project-overview)
   2. [DUT description](#12-dut-description)
   3. [Verification goals and targets](#13-verification-goals-and-targets)
   4. [Current status](#14-current-status)
   5. [Environment and tools](#15-environment-and-tools)
2. [Test plan](#2-test-plan)
   1. [Features to be verified](#21-features-to-be-verified)
   2. [Stimulus strategies](#22-stimulus-strategies)
   3. [Coverage model](#23-coverage-model)
   4. [Summary of planned tests](#24-summary-of-planned-tests)
3. [Preliminary schedule](#3-preliminary-schedule)
4. [References](#references)

## Revision history

| Version | Date | Description |
|---------|------|-------------|
| 0.1 | 13/11/2026 | Initial version: introduction, DUTs, targets, test plan, coverage and preliminary schedule. |
| 0.2 | 14/11/2026 | Document refactoring to make it more readable. Correction of the models to match the current state of the project. |
| 0.3 | 28/11/2026 | `soc_top` integrated (Boot ROM, fetch demux, GPIO, memories on OpenRAM macros). Status, tools and paths updated to the repository (`verif/`, the C++ coprocessor model, Spike from `make riscv-tools`, the retirement monitor in place of RVFI). GPIO features and SYS-08 (end of test on the pins) added; SYS-07 and G10 rewritten without a LEC tool; Table 7 points to the real tests and regression lists. |
| 0.4 | 03/12/2026 | Top-level verification environment completed assuming block-validated core, DMA and coprocessor (system focus on dataflow, configuration, routing, error handling, CDC, mid-run reset and external pins). Added SYS-09 to SYS-15, `top_dma_scoreboard` (connecting `dma_axi_agt`), `top_obi_coverage`, `top_gpio_monitor`, BUSY-aware `top_reg_predictor`, reset-aware scoreboards and Spike cosim, `soc_top_sva`, external stimulus objects (`verif/uvm/top/seq/`), 7 new `soc_*` tests (T36–T42), `top.ccf` coverage configuration (excluding vendor IP and enabling parameterized RTL modules), and enhanced IMC reporting. |
| 0.5 | 06/12/2026 | Full block-level DMA UVM environment completed ([`verif/uvm/dma`](../../verif/uvm/dma/README.md)): optional active 128-bit subordinate memory model in `axi_agent` (`UVM_PASSIVE` default), byte-granular RAL + BUSY-aware predictor, cycle-accurate 3D burst/stream scoreboard, 19 covergroups (322 bins), 49 bound DMA SVAs (`dma_sva.sv`), 9 UVM tests (T19–T23d), `dma/{smoke,nightly,gls}.list` and `dma.ccf`. Added DMA-08 to DMA-10. Pre-fix runs caught 3 RTL bugs (`dma_regs.sv:115` zero-length `BUSY` hang, `dma_rd_ch.sv:110` AXI4-Stream `tvalid` drop on read error under backpressure, `dma_wr_ch.sv:111` excess C-stream beat consumption past transfer length), all fixed and verified on both `dma` (IMC coverage & GLS+SDF) and `soc_top` (`soc_dma_zero_len_test` passing). |
| 0.6 | 06/12/2026 | System-level `soc_top` coverage closure, SVA update, synthesis/STA and SDF GLS sign-off: mapped `soc_dma_zero_len` to explicit `ProgDmaZeroLen` bin in `top_coverage.svh` (321 bins total), added 6 per-channel DMA assertions (`a_done_err_mutex`, `a_busy_clear_on_done_err`) to `soc_top_sva.sv` (`u_dma` now 7/7), removed `top.vRefine` to report raw IMC metrics, and merged `top/nightly COV=1` (**69/69 pass**, **100.00% functional** 321/321 bins, **94.00% DUT assertions** 47/50, 109/142 total, 0 failures). Added IEEE 1364 `specify` block (`DELAY = 0`) to the OpenRAM behavioral model `sram_sp_2048x32_m8.v` so SDF back-annotates the actual `clk0 → dout0` arc (`0.365 ns`) instead of the arbitrary `3 ns` placeholder (eliminating all `SDFNSB` warnings and 10 ns `SDF=1` setup failures). Re-synthesized `soc_top` at FreePDK45 `slow` 10 ns (`+0.001 ns` slack, 62 600 cells, 17 437 FFs, 0 latches; STA `+0.001 ns`), expanded `top/gls.list` to 15 runs (adding `soc_dma_zero_len_test`, `soc_dma_err_test`, `soc_dma_3d_test`), and passed **15/15 `top/gls`** (8 zero-delay + 7 `SDF=1`, **0 timing violations**). |
| 0.7 | 06/12/2026 | `riscv-arch-test` (ACT4) compliance, `rv32_core`/`coproc_top` coverage & regression/Makefile cleanup (T05 closed): merged PR #21 adding Priv 1.12 read-only-zero CSRs (`mstatush`, `mconfigptr`, `mhpmevent3..31`, `mhpmcounter3..31(h)` in `1380671`), CLINT/interrupt generator in `tb_rv32_core_cosim`, GCC 15.2.0 + `mise` (`uv`, Ruby/`udb`) + `sail_riscv_sim 0.16`, passing **84/84 ACT4 tests** (`I` 39, `Zicsr` 6, `Sm` 27, `Exceptions` 4, `InterruptsSm` 8; 536 365 retired insns vs. Sail). Added [`core.ccf`](../../verif/uvm/core/core.ccf) and [`coproc.ccf`](../../verif/uvm/coproc/coproc.ccf), Priv 1.12 CSR bins & `I_ECALL`/`I_EBREAK` sampling in `core_coverage.svh`, expanded `sw/tests/{csr,trap}`, and fixed soft-constraint overrides in `obi_seq_lib.svh` and `irq_seq_lib.svh`. Consolidated regressions (`23 → 17` lists) into uniform per-block (`BLOCK=` required) `unit` (default), `uvm`, `gls`, `core/arch` and virtual `@smoke` tiers (`TAGS=` filtering), integrated `ARCH_TEST=1` into `core/uvm.list` for **one unified IMC DB** (`build/cov/<sim>/<block>/<tier>/`, projecting `tb_rv32_core_cosim.dut` → `tb_core.dut`), replaced all 48 `SEED=random` entries with fixed seeds (enforced in `regress.py`), unified `ACT_SIM` → `SIM`, consolidated `setup.sh` into `scripts/env.sh` + `scripts/install_riscv_tools.sh`, and split the root `Makefile` with `rtl/blocks.mk` and `scripts/help.mk`. Re-verified raw IMC coverage (no `.vRefine`): `core/uvm` (**132/132** / 215 merged runs: **99.48% Block, 99.35% Branch, 100.00% Expr, 90.30% Toggle, 100.00% Assertion 7/7, 79.53% Functional 307/386**), `coproc/uvm` (**15/15**: **99.50% Block, 99.60% Branch, 100.00% Expr, 100.00% FSM, 100.00% DUT Assertion, 97.67% Functional 42/43**) and `dma/uvm` (**18/18**: **99.72% Block, 100.00% Functional 322/322**). Existing `rv32_core` and `soc_top` synthesized netlists predate `1380671`. |
| 0.8 | 12/12/2026 | Netlists and figures for the final report: re-synthesized every block top and `soc_top` on the current RTL at FreePDK45 `slow` 10 ns (`rv32_core` after `1380671`: **+0.730 ns**, 21 526 µm²; `soc_top` **+0.001 ns**, 1 722 973 µm², 0 latches, STA **+0.002 ns** `slow` / **+2.852 ns** `typical`) and re-ran every gate-level list on them: **`core/gls` 2/2, `coproc/gls` 4/4, `dma/gls` 7/7, `top/gls` 15/15**, 0 SDF timing violations. Added `PARAMS` and `SYN_TAG` to the synthesis flow and synthesized **three physical configurations of the systolic array** (`coproc_top` 4×4, 8×8, 16×16 with the 128-bit C stream: 40 641 / 109 938 / 378 310 µm² at 10 ns, f<sub>max</sub> of the array about 380 MHz at `slow`), reports in [`docs/reports`](../reports/README.md); `tb_coproc_top` now runs the 8×8 and 16×16 arrays too (9 236 checks). Figures: Figure 1 is now `soc-top-level` (the former `soc-overview` merged into it), the architecture detail is one figure per subsystem (`soc-architecture-*`), and Figure 2 shows the four environments, DMA included, in a classic UVM layout. |

---

## 1. Introduction

### 1.1 Project overview

The project is an ASIC SoC that combines a RISC-V host processor, a DMA and an accelerator that performs a single computation: C = A · B, with A and B in int8 and C in int32. The work is split among three blocks, each with a single function:

- **RV32I core** (`rv32_core`): in-house five-stage processor, RV32I + Zicsr, machine mode only. It runs the program, configures the DMA and the coprocessor through memory-mapped registers and handles interrupts. It has no custom instructions.
- **3-channel DMA**: reads A and B from the L2 memory over 128-bit AXI4 and delivers them as AXI4-Stream streams; receives C and writes it to the L2.
- **Coprocessor** (`coproc_top`): 8×8 output-stationary systolic array, 64 int8 MACs per cycle, in its own clock domain (`clk_acc_i`). It has no addresses: it consumes the streams in the order they arrive.

Traffic is split into three planes: control (32-bit AXI4-Lite), data (128-bit AXI4 and streams) and events (interrupts). The interconnect comes from the PULP `axi` library (v0.39.11) and from `common_cells` (v1.39.0), in `vendor/`. Every block and `soc_top` go through synthesis in Cadence Genus on FreePDK45 with the OpenRAM SRAM macros, which also feeds the area × f<sub>max</sub> comparative study.

Unlike a project with a single algorithm, this SoC does not have a single reference model. Verification relies on three:

1. **Spike** (instruction-by-instruction trace and DPI-C lock-step co-simulation) and **Sail** (`sail_riscv_sim 0.16`, official golden signatures for `riscv-arch-test` ACT4), for the core;
2. A *golden model* to validate matrix multiplication with int32 arithmetic with *wrap-around*, for the coprocessor: C++ called through DPI-C ([`verif/models/coproc`](../../verif/models/coproc/coproc_model.h)), used at block and at system level;
3. SystemVerilog transaction models for the DMA, the buses and the registers: routing and memory scoreboards with a shadow of the memories, and the UVM register model (RAL).

### 1.2 DUT description

[Figure 1](#fig-soc) shows the SoC and [Table 1](#tab-levels) the three levels at which it is verified. Each block enters the SoC only after passing in its own environment.

<a id="fig-soc"></a>
**Figure 1 —** SoC top level. Blue: in-house RTL blocks (with a dark strip: OpenRAM SRAMs); amber: interconnect; red: OBI bridges and the coprocessor's CDC; orange dash-dot outline: the array's clock domain, which only `coproc_top` crosses; dashed red: interrupts. Thick lines are 128-bit AXI4, teal lines AXI4-Stream. The inside of each block is in the [architecture figures](../README.md#figures) (`soc-architecture-*`).
![SoC top-level block diagram](../figures/soc-top-level.svg)

<a id="tab-levels"></a>
**Table 1 —** Verification levels, DUTs and environments.

| Level | DUTs | Environment |
|-------|------|-------------|
| L1 Unit | Core: `rv32_alu`, `rv32_decoder`, `rv32_imm_gen`, `rv32_regfile`, `rv32_hazard`, `rv32_branch_pred`, `rv32_pc`, `rv32_csr`, `rv32_load_align`, `rv32_store_align`. Coprocessor: `coproc_mac`, `coproc_pe`, `coproc_skew`, `coproc_pe_array`. Memories and primitives: `prim_ram_1p`, Boot ROM, I-TCM, D-TCM, L2 bank, fetch demux. Peripherals: timer, GPIO. | Directed SystemVerilog testbenches in `verif/unit/<block>/` (`tb_rv32_*`, `tb_coproc_*`, `tb_mem_*`, `tb_periph_*` ...). |
| L2 Block | `rv32_core`; `coproc_top`; `dma_top`; `bus_top` (OBI→AXI4 and OBI→AXI4-Lite bridges with the interconnects). | UVM environments in `verif/uvm/` (`core`, `core_pc`, `coproc`, `dma`), reusable agents in `verif/uvm/agents/` (OBI, AXI4, AXI4-Lite, AXI4-Stream) and the block's reference model; the core against Spike (`tb_rv32_core_cosim` and `verif/uvm/core`); directed block testbenches for the DMA units and the interconnect. |
| L3 System | `soc_top`. | [`verif/uvm/top`](../../verif/uvm/top/README.md): C and assembly programs from `sw/tests` loaded into the memories; passive agents on every internal port, scoreboards, RAL, Spike in lock-step. |

<a id="tab-map"></a>
**Table 2 —** Address map: what each port sees.

| Base | Size | Region | Fetch | `lw`/`sw` | DMA | Path |
|------|------|--------|:-----:|:---------:|:---:|------|
| `0x0000_0000` | 4 KiB  | Boot ROM, reset vector | ● | — | — | instruction port |
| `0x1000_0000` | 32 KiB | I-TCM: program | ● | — | — | instruction port |
| `0x1001_0000` | 32 KiB | D-TCM: data, stack, `.rodata` | — | ● | — | direct OBI, 1 cycle |
| `0x2000_0000` | 64 KiB | L2 SRAM: A, B and C | — | ● | ● | OBI→AXI4 |
| `0x4000_0000` | 4 KiB  | Timer registers | — | ● | — | OBI→AXI4-Lite |
| `0x4000_1000` | 4 KiB  | DMA registers | — | ● | — | OBI→AXI4-Lite |
| `0x4000_2000` | 4 KiB  | Coprocessor registers | — | ● | — | OBI→AXI4-Lite→CDC |
| `0x4000_3000` | 4 KiB  | GPIO registers | — | ● | — | OBI→AXI4-Lite |

Any other address: access fault (`mcause` 1 on fetch, 5 on a load, 7 on a store). A fetch is decoded by the fetch demux (Boot ROM or I-TCM, `instr_err` elsewhere); a data access by the demux of the data port, the control crossbar (DECERR in the window `0x4000_0000`–`0x4FFF_FFFF` outside the peripherals) or the peripheral (SLVERR).

#### 1.2.1 Core

Classic IF, ID, EX, MEM, WB pipeline, with two ports (instruction and data). IF/ID has no instruction register: the instruction memory holds its output while `instr_req_o` is 0, and `instr_req_o = ~stall`. ID reads the register file, decodes, predicts branches and computes the forwarding selectors, which are registered in ID/EX. EX resolves branches and JALR (Jump and Link Register) and issues the data request (OBI — Open Bus Interface) with the address straight from the adder.

MEM is the commit point: CSRs (Control and Status Registers), exceptions, interrupts and MRET (Machine trap return). `freeze` stalls the whole pipeline when MEM is waiting for `data_rvalid_i` or EX is waiting for `data_gnt_i`. Documented costs: JAL and backward branch, 1 cycle; misprediction and JALR, 2 cycles; trap and MRET, 3 cycles; load or CSR followed by a use, 1 cycle.

#### 1.2.2 Coprocessor

Software writes `DIM_M`, `DIM_N`, `DIM_K` and `CTRL.START`. `coproc_top` carries the job start into the `clk_acc_i` domain through a two-phase handshake, and the three streams through asynchronous FIFOs. `coproc_core` computes the 8×8 tiles of C in row order: K data steps, 14 drain steps with zeros and 16 128-bit values on the C stream. `STATUS.DONE` indicates that the last beat has left the array, not that it has reached the L2.

#### 1.2.3 DMA

Three fixed channels: 0 (L2→A, 64 b), 1 (L2→B, 64 b) and 2 (C→L2, 128 b). Each channel moves a 3D block: `CNT2` planes of `CNT1` rows of `LEN` bytes, starting at `ADDR + p·STRIDE2 + r·STRIDE1`. The true end of the job is the `DONE` of channel 2, which raises the external interrupt.

### 1.3 Verification goals and targets

#### 1.3.1 General goal

Show, with measurable evidence, that each block implements its specification (detailed in the READMEs under `rtl/`) and that the integrated SoC correctly executes the matrix-multiplication flow described in `sw/README`, from reset to the end of the job by interrupt. This includes equivalence of the core with Spike instruction by instruction, bit-exact equivalence of the coprocessor and the system with the C++ golden model, and preservation of this behavior in the synthesized netlist.

#### 1.3.2 Specific goals

- **G1.** Verify each unit in isolation before integration.
- **G2.** Core: compliance with RV32I + Zicsr in Machine mode (riscv-arch-test) and co-simulation with Spike at every retired instruction, including traps and interrupts.
- **G3.** Core: exercise the microarchitecture (forwarding, stalls, prediction, simultaneous redirects, freeze) with random instruction generation and random bus latencies.
- **G4.** Coprocessor: bit-exact equivalence of the C stream with the model for all valid dimensions, with backpressure and varied clock ratios.
- **G5.** DMA: 3D address patterns, legal AXI4 bursts, 128→64-bit splitting and error handling.
- **G6.** Buses and peripherals: address decoding, non-posted bridges, error responses, timer and GPIO.
- **G7.** System: `sw/tests` programs from boot to the end of the job, with polling and with interrupt, including the timer as a watchdog.
- **G8.** Coprocessor CDC: structural check and simulation with asynchronous clocks.
- **G9.** Measure and close code and functional coverage per block, with regression merge in IMC.
- **G10.** RTL × netlist: the block and SoC tests rerun on the synthesized netlists, without and with SDF (FreePDK45, slow corner), and STA at the typical and slow corners. *Changed in v0.3:* no equivalence checker (Conformal LEC) is available, so equivalence is shown by gate-level simulation of the same tests instead of formally.

<a id="tab-targets"></a>
**Table 3 —** Quantitative targets (closure criteria).

| Metric | Target |
|--------|--------|
| Plan features ([Table 5](#tab-features)) with an associated, passing test | 100 % |
| riscv-arch-test (ACT4: RV32I, Zicsr, Sm 1.12) | 100 % of self-checking signatures matching Sail |
| Spike co-simulation mismatches in the core random regression (≥ 10 seeds) | 0 |
| Coprocessor mismatches with the model | 0 |
| `sw/tests` programs on `soc_top`, Spike in lock-step | 100 % passing, 0 mismatches |
| Functional coverage (covergroups in [Section 2.3](#23-coverage-model)) | 100 % (justified exclusions) |
| Line / block coverage, per block | ≥ 98 % |
| Branch and expression coverage, per block | ≥ 95 % |
| FSM coverage: states and transitions | 100 % |
| Assertion (SVA) and protocol checker failures in the regression | 0 |
| Open high-severity bugs | 0 |

#### 1.3.3 Out of scope (non-functional requirements)

Timing and area (covered by synthesis and STA); power; physical verification; formal property verification beyond structural CDC (no LEC tool, see G10); the M, A and C extensions and the S and U modes; the PULP IP itself (treated as trusted: only its integration is verified). Array performance is measured and recorded, but it is not a pass criterion.

### 1.4 Current status

<a id="tab-status"></a>
**Table 4 —** Status of each block as of the date of this plan.

| Block | RTL | Existing verification |
|-------|-----|-----------------------|
| Core (`rv32_core`) | complete (Priv 1.12 CSRs added in `1380671`), synthesized (`slow` 10 ns, +0.730 ns) | Unit TBs & `tb_rv32_core_cosim` (`core/unit`, 63 runs incl. Spike trace cosim with waits, CLINT + IRQ generator); [`verif/uvm/core`](../../verif/uvm/core/README.md) (`core/uvm`: **132/132** entries / 215 merged runs — `core_pc` + 127 Spike lock-step DPI-C runs + 84 ACT4 ELFs in 1 IMC DB via `core.ccf`, **99.48% Block**); standalone [`verif/arch-test`](../../verif/arch-test/README.md) (`core/arch`, **84/84 pass** vs. Sail); gate level with SDF (`core/gls`, 2/2 on the netlist re-synthesized after `1380671`). |
| Coprocessor (`coproc_*`) | complete, top with CDC; synthesized as 4×4, 8×8 and 16×16 arrays ([reports](../reports/coproc-array/README.md)) | Unit TBs (`coproc/unit`, 2 runs); [`verif/uvm/coproc`](../../verif/uvm/coproc/README.md) (`coproc/uvm`, **15/15 pass**, `coproc.ccf`, C++ model, T13–T17, **99.50% Block / 97.67% Functional**); gate level with SDF (`coproc/gls`, 4/4). |
| DMA (`dma_top`) | complete | Directed TBs (`dma/unit`, 4 runs: `tb_dma_regs`, `tb_dma_addr_gen`, `tb_dma_top`, `tb_dma_coproc`); full UVM environment ([`verif/uvm/dma`](../../verif/uvm/dma/README.md): `dma/uvm`, **18/18 pass**, 9 tests T19–T23d, 19 covergroups / 322 bins = **100.00% Functional**, **99.72% Block**, 49 bound SVAs, `dma.ccf`); gate level with SDF (`dma/gls`, 7/7); at system level through `top_dma_scoreboard`. |
| Buses (`bus_top`) | complete: data-port demux, two bridges, 2×2 AXI4 and 1×4 AXI4-Lite crossbars (PULP IP) | Directed and fixed-seed random TBs (`bus/unit`, 13 runs: `tb_soc_pkg`, `tb_bus_*`), `bus_obi_sva`. |
| Memories and `prim_` | complete: TCMs, L2 banks, Boot ROM, fetch demux, on generic arrays or OpenRAM macros (`MEM_TECH`) | Directed TBs on both primitives (`mem/unit` 10 runs, `prim/unit` 3 runs); `fetch_sva`. |
| Timer, GPIO | complete | Directed TBs (`periph/unit`, 6 runs: `tb_periph_timer` with a cycle-exact reference, `tb_periph_gpio`). |
| `soc_top` | integrated and synthesized (`slow` 10 ns, `+0.001 ns`, 0 latches, on the current RTL) | [`verif/uvm/top`](../../verif/uvm/top/README.md): 19 tests (T27–T44 incl. T37b), every `sw/tests` program, Spike in lock-step (reset-aware), passive monitors on all internal buses including DMA AXI4, 14 covergroups (321 bins, 100.00% in `top/uvm`, no `.vRefine`), `soc_top_sva`, external GPIO/reset stimulus (`seq/`), `top.ccf` + IMC merge; gate level with SDF (`top/gls`, 15/15 pass, 0 timing violations). |

### 1.5 Environment and tools

- **Simulation:** Cadence Xcelium (`xrun`), SystemVerilog, SVA and UVM; Verilator for directed unit testbenches and standalone `arch-test`. Waveforms in SimVision. UVM environments in `verif/uvm/`, directed testbenches in `verif/unit/`, fixed-seed regression lists in `verif/regress/<block>/<tier>.list` (`make regress BLOCK=<block> [TIER=unit|uvm|gls|arch|smoke] [TAGS=...]`; `BLOCK=` is required, default `TIER=unit`).
- **Coverage:** Cadence IMC (per-block merge into `build/cov/<sim>/<block>/<tier>/`, reported raw with no `.vRefine` files unless passed manually via `COV_REFINE=`).
- **Core models:** **Spike** (`--isa=rv32i_zicsr --priv=m`, built without root by `make riscv-tools`) in two forms: (1) post-run retirement-trace comparison (`tb_rv32_core_cosim` in `core/unit`, driven by the simulation-only RVFI tracer [`rv32_rvfi.sv`](../../rtl/core/rv32_rvfi.sv) enabled under `` `define RVFI ``), and (2) live DPI-C lock-step co-simulation ([`verif/models/README.md`](../../verif/models/README.md), [`spike_cosim_pkg.sv`](../../verif/models/riscv/spike_cosim_pkg.sv)) used both at block level (`verif/uvm/core` via RVFI) and at system level (`verif/uvm/top` via `top_retire_if`). **Sail** (`sail_riscv_sim 0.16`, also installed by `make riscv-tools`) generates expected signatures for `riscv-arch-test` ACT4.
- **Coprocessor and system model:** C++ through DPI-C ([`verif/models/coproc`](../../verif/models/coproc/coproc_model.h)): registers, A and B beats in, C words out (int8×int8→int32 with wrap-around). The scoreboards call it directly; the system tests also compute C from A and B and compare the L2.
- **Software:** xPack RISC-V GCC 15.2.0 (`-march=rv32i_zicsr -mabi=ilp32`, `make riscv-tools`, which also installs `mise`, `uv`, Ruby/`udb` and `sail_riscv_sim 0.16` into `.venv/riscv/bin`); `riscv-arch-test` ACT4 ([`verif/arch-test`](../../verif/arch-test/README.md), **84/84 pass**); riscv-dv (SV/UVM instruction generator that runs on Xcelium); `sw/tests` programs, built for the flat co-simulation memory or for `soc_top` (`PLATFORM=soc`).

[Figure 2](#fig-env) shows the three block environments and the system one, all drawn the same way: the `tb` module holds the test, the test the environment; in the environment the agents (sequencer, driver, monitor) sit on the interfaces of the DUT, their monitors feed the scoreboards, and the reference models and coverage sit above. Agents are written once and reused: the AXI4-Lite agent with the RAL serves the coprocessor, the DMA and, on `soc_top`, the timer, the DMA and the GPIO; the AXI4-Stream agents serve the coprocessor and the DMA streams; the OBI agent serves `verif/uvm/core` (active) and `soc_top` (passive); the AXI4 agent provides an optional active 128-bit subordinate memory model for `verif/uvm/dma` (`UVM_ACTIVE`, with sparse storage, error injection and `RID` beat interleaving) and defaults to `UVM_PASSIVE` on `soc_top` ([Figure 2d](#fig-env), [`verif/uvm/top`](../../verif/uvm/top/README.md)).

<a id="fig-env"></a>
**Figure 2a —** `rv32_core` block environment. Blue outline: UVM agents, with their sequencer, driver and monitor; red: scoreboards and SVA; green: reference models (Spike, DPI-C); amber: coverage; black: the DUT. Blue arrows are TLM connections, black arrows signals. Interrupts reach Spike through the `mip` that the RVFI monitor records at commit.

![rv32_core verification environment](../figures/verification-envs-rv32_verif_env.svg)

**Figure 2b —** `coproc_top` block environment: the RAL on AXI4-Lite, A and B stream masters, a C stream slave with random `TREADY`, two asynchronous clocks; the C++ golden model through DPI-C.

![coproc_top verification environment](../figures/verification-envs-coproc_verif_env.svg)

**Figure 2c —** `dma_top` block environment: the AXI4-Lite and AXI4-Stream agents of Figure 2b with an active AXI4 subordinate that models the L2 (error injection, back-pressure, `RID` interleaving) and the `dma_job` burst predictor.

![dma_top verification environment](../figures/verification-envs-dma_verif_env.svg)

**Figure 2d —** `soc_top` environment. Every bus agent is passive (monitor only) on an internal port; the program and its data are loaded through the backdoor and the run ends on `gpio_o`. Columns: observed ports, their scoreboard, and the model it is checked against. The DUT is one box: its inside is in Figure 1 and the architecture figures.

![soc_top verification environment](../figures/verification-envs-soc_verif_env.svg)

---

## 2. Test plan

### 2.1 Features to be verified

**Methods:** **D** = directed test, **R** = constrained random, **A** = assertion, **M** = reference model comparison, **C** = functional coverage, **F** = structural/formal check, **G** = gate-level simulation of the synthesized netlist.
**Priority:** **H**igh, **M**edium, **L**ow.

<a id="tab-features"></a>
**Table 5 —** Features to be verified.

**Core: reset and fetch**

| ID | Feature | Expected behavior / criterion | Method | Pri. |
|----|---------|-------------------------------|--------|:----:|
| CORE-01 | Reset and boot | With `rst_ni=0`: PC at `BootAddr`, valid bits at 0. The first fetch is at `BootAddr` and nothing is written before the first instruction. | D, A | H |
| CORE-02 | Instruction port contract | `instr_req_o = ~stall`; the instruction held in IF/ID does not change during a stall; the PC only advances with IF/ID. | A, R | H |
| CORE-03 | Fetch error | `instr_err_i` raises a fetch access fault (`mcause` 1) with no effect from the instruction. | D, M | H |

**Core: instruction set**

| ID | Feature | Expected behavior / criterion | Method | Pri. |
|----|---------|-------------------------------|--------|:----:|
| CORE-04 | RV32I instructions | All integer instructions with results equal to Spike: arithmetic, logic, shifts (0, 31, upper bits of `rs2` ignored), signed and unsigned comparisons, LUI, AUIPC, FENCE as a no-op. | D, R, M | H |
| CORE-05 | Loads and stores | LB, LH, LW, LBU, LHU, SB, SH, SW at all allowed offsets; sign extension; byte enables; data replicated across lanes. | D, R, M | H |
| CORE-06 | Zicsr | CSRRW/S/C and immediate forms; `rs1=x0` or `zimm=0` does not write; unimplemented CSR or write to read-only `0xC00`–`0xFFF` (incl. `mconfigptr`) raises illegal instruction; read-only fields of `misa`, `mtval`, `mip` and Priv 1.12 hardwired-zero CSRs (`mstatush`, `mhpmevent3..31`, `mhpmcounter3..31(h)`) ignore writes. | D, R, M | H |
| CORE-07 | Illegal instructions | Undefined opcodes, M extension, invalid `funct3`/`funct7`, SYSTEM with `rd` or `rs1` other than 0 raise `mcause` 2. WFI is a no-op. | D, R, M | H |
| CORE-08 | Register `x0` | Writes ignored, including as the destination of a load and CSR; it is never a forwarding source. | D, R, M | H |

**Core: pipeline**

| ID | Feature | Expected behavior / criterion | Method | Pri. |
|----|---------|-------------------------------|--------|:----:|
| CORE-09 | Forwarding | Dependencies at distance 1, 2 and 3 instructions (EX/MEM, MEM/WB, write-through), on `rs1`, `rs2`, store data and CSR operand. | D, R, M, C | H |
| CORE-10 | Load-use and CSR-use | One stall cycle and one bubble; no stall when the instruction does not read the register (`rs1_ren`, `rs2_ren`). | D, A, C | H |
| CORE-11 | Static prediction | Backward branch predicted taken, forward not taken; JAL redirected in ID; misprediction and JALR corrected in EX. | D, R, M, C | H |
| CORE-12 | Redirect priority | Trap > EX > ID when they arrive together; an ID redirect waits for the end of the stall; an EX redirect repeated during a freeze has no effect. | D, A, C | H |
| CORE-13 | Freeze | `mem_wait` (late response) and `req_wait` (late grant) freeze the pipeline without losing or duplicating an instruction; the response is saved when it arrives during another freeze. | D, R, A | H |
| CORE-14 | Cycle costs | JAL and backward branch: 1 cycle; misprediction and JALR: 2; trap and MRET: 3; load-use: 1. Measured with directed sequences. | D | M |

**Core: data port (OBI)**

| ID | Feature | Expected behavior / criterion | Method | Pri. |
|----|---------|-------------------------------|--------|:----:|
| CORE-15 | OBI protocol | `req` held until `gnt`, with address, `we`, `be` and `wdata` stable; one outstanding request at a time; `gnt` and `rvalid` latencies from 0 to N cycles. | A, R | H |
| CORE-16 | Misaligned access | Misaligned LH, LW, SH and SW raise `mcause` 4 or 6 with no request on the bus. | D, M | H |
| CORE-17 | Access error | `data_err_i` raises `mcause` 5 or 7; the load does not write `rd`. | D, M | H |

**Core: traps and interrupts**

| ID | Feature | Expected behavior / criterion | Method | Pri. |
|----|---------|-------------------------------|--------|:----:|
| CORE-18 | Exceptions | Each cause (0, 1, 2, 3, 4, 5, 6, 7, 11): correct `mepc` and `mcause`, `mtval=0`, jump to `mtvec`, MIE→MPIE. | D, M | H |
| CORE-19 | Precise exceptions | No instruction younger than the trapping one writes a register, CSR or memory; the EX request is dropped when MEM traps in the same cycle. | D, R, A, M | H |
| CORE-20 | Interrupts | MEI and MTI with `mstatus.MIE` and `mie`; external has priority over timer; taken in MEM, with `mepc` equal to the replaced instruction; level-sensitive lines. | D, R, M, C | H |
| CORE-21 | Interrupt with pending access | Not taken over a load or store whose request has already been issued or is waiting for grant (`irq_allowed`); taken right after. | D, C | H |
| CORE-22 | MRET | MIE←MPIE, MPIE←1, return to `mepc`; with a pending, enabled interrupt, re-enters the handler. | D, M | H |
| CORE-23 | Counters | `mcycle` counts every cycle; `minstret` only retired instructions; a write replaces that cycle's increment; upper halves. | D, A | M |

**Coprocessor (`coproc_top`)**

| ID | Feature | Expected behavior / criterion | Method | Pri. |
|----|---------|-------------------------------|--------|:----:|
| COP-01 | Registers | `CTRL`, `STATUS`, `DIM_M/N/K`: RW, RO and W1C; `START` reads as 0; `WSTRB` honored; out-of-map offset responds SLVERR. | D, R | H |
| COP-02 | Busy | With `BUSY`: `START` and writes to `DIM_*` ignored (OKAY with no effect); an accepted `START` clears `DONE`; `DONE` at the end of the job. | D, A | H |
| COP-03 | Multiplication | C stream equal to the model, bit-exact, for M, N multiples of 8 and K from 1 to 2¹⁶−1, one or many tiles. | D, R, M | H |
| COP-04 | Stream format | A beat = column k of the panel (lane r); B = row k of the panel (lane c); C in tiles in row order, each tile by rows, 4 int32 per beat, lowest column in the low bits, 16 beats per tile. | D, M | H |
| COP-05 | Extreme values | −128 × −128, 127 × −128, zeros, large K; int32 accumulation with wrap-around, no saturation. | D, M | H |
| COP-06 | Backpressure | `tvalid` on A and B with independent gaps; `c_tready` low for random periods; result unchanged. | R, M, C | H |
| COP-07 | Back-to-back jobs | The next job starts clean (diagonal clr, skew emptied by the drain), including with different dimensions. | D, R, M | H |
| COP-08 | Clock crossing | `clk_acc_i` faster, slower, equal and with random phase (ratios from 1:4 to 4:1); job start and end cross once; FIFOs lossless. | R, A, M, F | H |
| COP-09 | Reset | Reset during the job in each state (load, drain, output); the `clk_acc_i` reset is synchronized internally; clean operation afterwards. | D, R | H |
| COP-10 | Non-standard dimensions | M or N not multiples of 8, M or N < 8, `DIM_K=0`: behavior according to the decision on item P1. | D | H |
| COP-11 | Performance | Measured cycles per tile: K + 14 (drain) + 16 (output) at minimum. Recorded, no pass criterion. | D | L |

**DMA**

| ID | Feature | Expected behavior / criterion | Method | Pri. |
|----|---------|-------------------------------|--------|:----:|
| DMA-01 | Registers | Per channel (base + `0x20`·channel): `ADDR`, `LEN`, `CNT1`, `STRIDE1`, `CNT2`, `STRIDE2`, `CTRL`, `STATUS`; self-clearing `START`; `DONE` and `ERR` W1C; writes ignored while `BUSY`. | D, R | H |
| DMA-02 | 3D addressing | Row r of plane p at `ADDR + p·STRIDE2 + r·STRIDE1`, `LEN` bytes; stride 0 repeats the data; `CNT`=1. | D, R, M | H |
| DMA-03 | AXI4 bursts | INCR bursts that never cross 4 KiB, correct sizes and `WSTRB` at the edges; reads on channels 0 and 1 in parallel with the write on channel 2. | R, A, M | H |
| DMA-04 | Streams | Channels 0 and 1 split each 128 b beat into two 64 b beats, low half first; channel 2 receives 128 b; backpressure in both directions. | D, R, M | H |
| DMA-05 | Errors | A SLVERR or DECERR response (single-beat, first, mid, last or all beats) sets `ERR` and stops the channel without affecting the others; read channels preserve AXI4-Stream `TVALID`/`TDATA` stability if a pre-error beat was already stalled under `TREADY=0`. | D, R, A, C | H |
| DMA-06 | Interrupt | `irq_o` at 1 while any channel with `IRQ_EN` has `DONE` or `ERR`; drops on W1C or with `IRQ_EN=0`; hardware `DONE`/`ERR` wins over same-cycle W1C. | D, A, C | H |
| DMA-07 | `sw/README` programming | With the `sw/README` values for T<sub>i</sub> and T<sub>j</sub>, channels 0 and 1 generate exactly the panel sequence the coprocessor expects (single tile, row, column, grid and odd K). | D, M, C | H |
| DMA-08 | Zero-length & odd 8 B rows | Starts with `LEN=0`, `CNT1=0` or `CNT2=0` assert `DONE` immediately with `BUSY=0` and issue zero AXI4/stream traffic (channel remains usable afterwards); read channels (Ch0/Ch1) support odd 8-byte aligned `LEN` by dropping the unused high 64-bit half at end of row. | D, R, A, M, C | H |
| DMA-09 | Mid-operation async reset | Asynchronous `rst_ni` asserted in every active FSM state (`RdReqAr`, `RdWaitR`, `RdDrain`, `WrWaitDat`, `WrReqAw`, `WrSendW`, `WrWaitB`, `AddrRun`) clears registers, FIFOs, `irq_o` and in-flight state cleanly, followed by valid 3-channel recovery. | D, R, A, C | H |
| DMA-10 | Read arbitration & C-stream bounding | Round-robin AR arbiter locks grant under `ARREADY=0`, alternates `ar_prio_q` fairly under dual-read contention and accepts interleaved `RID` R beats; Ch2 bounds `c_tready_o` strictly to configured transfer beats so early next-job beats are never consumed during `WrWaitB` or left stale in the FIFO. | D, R, A, M, C | H |

**Buses and memories**

| ID | Feature | Expected behavior / criterion | Method | Pri. |
|----|---------|-------------------------------|--------|:----:|
| BUS-01 | Decoding | Each region reached through the right port; an out-of-map address raises an access fault (`mcause` 1, 5 or 7); the data port does not read Boot ROM or I-TCM. | D, M | H |
| BUS-02 | OBI→AXI4 bridge | 8-, 16- and 32-bit accesses on the 128 b bus with correct lane and `WSTRB`; non-posted (`rvalid` only after B or R). | D, R, A | H |
| BUS-03 | OBI→AXI4-Lite bridge | Same for registers; SLVERR and DECERR become `data_err_i`. | D, R, A | H |
| BUS-04 | AXI4 interconnect | Arbitration between core and DMA on the L2 without starvation; simultaneous accesses to banks 0 and 1. | R, A, C | M |
| BUS-05 | Instruction memory | Boot ROM and the fetch demux hold their output (and `instr_err`) with `req=0`, like the I-TCM; a fetch outside both answers `instr_err` with 0. | D, A | H |
| BUS-06 | Memories | D-TCM responds in 1 cycle with byte enables; 64 KiB L2 in two banks; Boot ROM initialized. | D, M | M |

**Timer and GPIO**

| ID | Feature | Expected behavior / criterion | Method | Pri. |
|----|---------|-------------------------------|--------|:----:|
| TMR-01 | Counting | `mtime` counts `clk_i` cycles; 64-bit read consistent with the software procedure when the low 32 bits roll over. | D | M |
| TMR-02 | Compare | `irq_timer_i` at 1 while `mtime >= mtimecmp`; drops when a larger `mtimecmp` is written; two-part write without a spurious trigger. | D, A | H |
| GPIO-01 | Outputs | `GPIO_OUT` drives `gpio_o` from the cycle after the write and reads back; `WSTRB` honored (byte and halfword stores of the core). | D, M | M |
| GPIO-02 | Inputs | `GPIO_IN` reads `gpio_i` through a two-flop synchronizer: two cycles of `clk_i` late. | D | M |
| GPIO-03 | Errors | A write to `GPIO_IN` and any other offset answer SLVERR and change nothing. | D | M |

**System (`soc_top`)**

| ID | Feature | Expected behavior / criterion | Method | Pri. |
|----|---------|-------------------------------|--------|:----:|
| SYS-01 | Boot | The Boot ROM sets the stack to the top of the D-TCM and jumps to `0x1000_0000`; `.rodata` in the D-TCM. | D | H |
| SYS-02 | End-to-end multiplication | `soc_matmul` with polling: C in the L2 equal to the model, for various M, N, K up to the buffer limit (88×88), jobs back to back. | D, R, M | H |
| SYS-03 | End by interrupt | The handler sees `mcause = 0x8000_000B`, clears `DONE`/`ERR` and returns; the program finishes. | D, M | H |
| SYS-04 | Timer watchdog | A misconfigured job (`DIM_*` different from the DMA programming) is detected by the timer, and the software recovers. | D | M |
| SYS-05 | Concurrent traffic | The core reads and writes the L2 during a job; the result does not change and nothing hangs. | R, M | M |
| SYS-06 | Co-simulation on the SoC | Spike tracks the core on `soc_top` in lock-step, in every system test: MMIO and L2 reads are forced into Spike, exceptions and interrupts at the commit where the core takes them. | M | M |
| SYS-07 | Netlist | The system tests pass on the netlist of `soc_top` without and with SDF (slow corner); STA clean at typical, reported at slow. *Changed in v0.3:* without Conformal LEC, equivalence is by simulation (G10). | G | H |
| SYS-08 | End of test on the pins | Every program ends with `GPIO_OUT = 0x8000_0000 \| code`, 0 for a pass; a trap nobody handles ends from the Boot ROM handler with `0x8BAD_0000 \| mcause`; the same tests decide pass or fail at RTL and at gate level. | D | H |
| SYS-09 | DMA error handling & recovery | DMA channels 0, 1 and 2 accessing addresses outside the L2 receive `DECERR` without reaching any L2 bank, set `STATUS.ERR`, raise `MEIP` only when `IRQ_EN=1` (holding it until all errored channels are cleared), and recover cleanly to run a valid matmul. | D, M, A, C | H |
| SYS-10 | Mid-operation async reset | Asynchronous `rst_ni` asserted mid-job (while core, DMA and coprocessor are active across load/drain/output phases) resets all peripherals/FSMs cleanly, reboots from Boot ROM (`0x0000_0000`) with Spike recreated in lock-step, and executes a clean post-reset matmul. | D, R, M, C | H |
| SYS-11 | Interrupt priority, masking & blocking | Simultaneous `MEIP` + `MTIP` takes external first (`MEI > MTI`), followed immediately by `MTIP` upon `MRET` (`CORE-22`); masked rises per source trigger once unmasked; interrupts arriving during dense L2 traffic exercise `irq_allowed=0` blocking (`CORE-21`) and latency bins. | D, A, M, C | H |
| SYS-12 | SoC CDC & coprocessor flow stress | End-to-end `soc_top` runs across `clk_acc_i / clk_i` ratios from 1:4 (`2.5 ns`) to 4:1 (`40 ns`) and 1:1 (`10 ns`), multi-dimension back-to-back jobs across the full 3×3 tile grid and `K` bins (`1`, `2..7`, `8..64`, `65..65534`, `65535` via `STRIDE=0`), early A/B streams before `START`, coprocessor register accesses/writes while `BUSY`, and C backpressure under L2 Bank 1 contention. | D, R, M, C | H |
| SYS-13 | Full interconnect & DMA 3D stress | Byte/halfword/word accesses on D-TCM, all 4 L2 128-bit lanes of both banks, and all 4 peripherals; `SLVERR` read/write on Timer, DMA, Coprocessor and GPIO; direct back-to-back target transitions (`L2 <-> Periph`, `Periph <-> Periph`); DMA zero-length starts, 4 KiB burst boundary splitting on all 3 channels, 3D strides/counts, `IRQ_EN` on Ch0/Ch1, and DMA `BUSY` write protection. | D, A, M, C | H |
| SYS-14 | External GPIO stimulus & synchronizer | Active asynchronous external patterns driven onto `gpio_i` (`gpio_drive=1`, off-clock) are cleanly synchronized by the 2-FF synchronizer and read stably via `GPIO_IN`, checked together with pin-level `gpio_o` verification. | D, R, C | M |
| SYS-15 | OpenRAM macro RTL integration | System tests (`soc_boot`, `soc_matmul_irq`, `soc_dma_3d`) pass on `soc_top` RTL compiled with OpenRAM macro behavioral models (`MEM_TECH=openram45`). | D, M | H |

### 2.2 Stimulus strategies

The plan combines six strategies, from the most controlled to the broadest.

- **E1. Directed tests:** short assembly programs for the core (each exception, each hazard scenario, interrupt at a known position) and directed UVM sequences for the other blocks (access to each register, 8×8 job with K=1, reset in each state).
- **E2. Compliance:** `riscv-arch-test` ACT4 (`I`, `Zicsr`, `Sm`, `Exceptions`, `InterruptsSm` — 84 self-checking ELFs with expected signatures generated by `sail_riscv_sim` from [`verif/arch-test/sail.json`](../../verif/arch-test/sail.json) and UDB [`rv32-coproc.yaml`](../../verif/arch-test/rv32-coproc.yaml)). Runs on `tb_rv32_core_cosim` (flat 4 MiB RAM + CLINT at `0x0200_0000` + interrupt generator at `0x0C00_0000`) via `make arch-test` / `make regress BLOCK=core TIER=arch` (`SIM=verilator|xrun`, `COV=1`), and is also integrated inside `core/uvm.list` (`ARCH_TEST=1`) for unified IMC coverage; the real Harvard map is verified on `soc_top`.
- **E3. Random instructions:** riscv-dv with profiles: general, dependency-rich (hazards), branch-rich, CSR and traps, loads and stores with misalignment. Each program runs in co-simulation with Spike; several seeds per profile until coverage closes.
- **E4. Constrained-random transactions:** UVM sequences with `rand` for matrix dimensions and values (weighted toward extremes), DMA descriptors, `gnt` and `rvalid` latencies, `tvalid` gaps, `tready`-low periods, clock ratio and phase, and interrupt timing.
- **E5. System programs:** the `sw/tests` programs (the `soc_*` programs for boot, matmul with polling and with interrupt, watchdog, concurrent traffic, faults, timer and GPIO, and every generic program) compiled with `PLATFORM=soc` and loaded on `soc_top` through the backdoor, with A, B and the parameters (`SOC_ARGS`) written by the UVM test: random dimensions, data weighted toward the extremes.
- **E6. Error injection and negative cases:** bus error responses, out-of-map addresses, illegal and misaligned instructions, reset at any time, non-standard dimensions, `DIM_*` inconsistent with the DMA. The goal is to show deterministic recovery and document the operating limits.

#### 2.2.1 Response checking

- **Spike co-simulation:** at each retired instruction, the retirement monitor delivers `pc`, instruction, `rd` and written value, memory access and trap. Spike executes the same instruction and compares. Interrupts reach Spike through `mip` when the core takes them; reads of `mcycle` and of MMIO (and of the L2, shared with the DMA) have their value forced into Spike.
- **Coprocessor scoreboard:** compares each word of the C stream with the C++ model and reports the first mismatch with tile, row and column; on `soc_top` the same scoreboard watches the streams between the DMA and the coprocessor.
- **DMA checks:** at block level ([`verif/uvm/dma`](../../verif/uvm/dma/README.md)), `dma_scoreboard` tracks AXI4-Lite accesses cycle-accurately at `wr_fire`/`ar_fire`, pairs byte-granular RAL (`dma_reg_block` + BUSY-aware `dma_reg_predictor`), predicts every 3D INCR burst via `dma_job::predict_bursts()` (including 4 KiB splits and `MAX_BURST_BEATS=16`), verifies bit-exact 128→64 unpacking (incl. odd 8-byte rows) on A/B and 128-bit C-stream → W-beat data + excess beat detection on Ch2, checks zero-length `BUSY` clearing, error abort/isolation and `irq_o`, and is reset-aware and GLS-compatible; 49 RTL SVA properties (`dma_sva.sv`) check `dma_regs`, `dma_addr_gen`, FIFO bounds/empty-on-DONE, AXI4 attributes and round-robin AR arbitration. On `soc_top`, `top_dma_scoreboard` connects `dma_axi_agt`, both L2 bank monitors (filtered by master ID MSB), `periph_agt[DMA]` and `core_axi_agt` to check DMA→L2 routing (address, length, size, burst, data, strobes), `DECERR` outside the L2, 4 KiB boundary splitting, `BUSY` write-protection, Core×DMA bank overlap, and `cg_dma_*` coverage. Every DMA beat also goes through `top_mem_scoreboard` and `coproc_scoreboard`.
- **Routing, memory and GPIO scoreboards (`soc_top`):** `top_route_scoreboard` checks each core access at the port its address decodes to, unchanged, with that port's answer; `top_mem_scoreboard` checks the D-TCM and the L2 against a byte shadow, every read and, at the end, the whole contents through the backdoor; `top_gpio_monitor` checks `gpio_o` pin updates and SLVERR preservation against the GPIO AXI4-Lite port. All scoreboards and `top_cosim` are reset-aware across mid-operation resets.
- **RAL:** `mirror` and `check` of the timer, DMA (byte-granular fields) and GPIO registers through `top_reg_predictor` (extending `uvm_reg_predictor` to honor DMA `BUSY` write-ignore semantics) on the AXI4-Lite monitors; the coprocessor registers against its C++ model.
- **SVA assertions (in the agent interfaces and via `bind`):** OBI, AXI4, AXI4-Lite and AXI4-Stream protocols; the fetch port contract (`fetch_sva`); interrupts taken in time, only for a high line, with `MEI > MTI` priority and no X (`top_irq_if`); `soc_top_sva` bound to `soc_top`, `periph_timer` and `dma_regs` (no X on `gpio_o`/`irq_*` after reset, L2 banks always `OKAY`, DMA errors strictly `DECERR`, cycle-exact timer `mtime >= mtimecmp` and DMA `irq_o == |(irq_en & (done | err))`); `coproc_top` CDC start/done assertions; `prim_ram_1p` access checks.
- **End-of-test checks:** `tohost`, or the code on `gpio_o` (SYS-08); contents of C in the L2; zero outstanding transactions in OBI, AXI4 and AXI4-Lite agents (`check_phase`); coprocessor FIFOs empty and idle; DMA channels idle.

### 2.3 Coverage model

<a id="tab-coverage"></a>
**Table 6 —** Functional coverage groups.

| Covergroup | Main coverpoints / bins |
|------------|-------------------------|
| `cg_instr` (core) | Every RV32I + Zicsr instruction retired (48 bins incl. `ECALL`/`EBREAK` sampled on trap; `core_coverage`). |
| `cg_hazard` (core) | Producer kind (`ALU, load, CSR, link`) × consumer kind (`ALU, branch, JALR, load/store addr, store data, CSR`) × distance (`1, 2, 3`) (`core_coverage`). |
| `cg_branch` (core) | Each of the 6 conditional branches (`BEQ/BNE/BLT/BGE/BLTU/BGEU`) × taken / not taken (`core_coverage`). |
| `cg_trap` (core) | Each trap category (`ECALL, EBREAK, illegal, fetch fault, load fault, store fault, misaligned`; `core_coverage`). |
| `cg_csr` (core) | All 22 implemented CSR bins (incl. Priv 1.12 `mstatush`, `mconfigptr`, `mhpmevent`, `mhpmcounter(h)`) × all 6 CSR ops (`CSRRW/S/C[I]`, ignoring `CSRRW[I]` on read-only CSRs; `core_coverage`). |
| `cg_obi` (core), `cg_obi` & `cg_obi_l2_lanes` (SoC) | Core (`core_coverage`): `we`, size (`B/H/W`), offset, `gnt` wait (`0, 1, 2–3, >=4`), `rsp` wait (`0, 1, 2–3, >=4`), `err` and crosses. SoC (`top_obi_coverage`): `gnt` wait (`0, 2, >=3`), `rvalid` wait (`1, 2–4, >=5`), `we × err`, all 7 legal `be` patterns, and L2 128-bit lane (`0..3`) × size (`1, 2, 4`) × `we`. |
| `cg_cop_cfg` | M/8 and N/8 (`1, 2–4, >=5`); K (`1, 2–7, 8–64, 65–65534, 65535`); shape (`Single, Row, Column, Grid`); `M/8 × N/8` grid (`coproc_coverage`, `per_instance=1`). |
| `cg_cop_flow` | gap on A, on B, on both; `c_tready` stalls; clock ratio (`faster, equal, slower`); register access while `BUSY`; early A/B beats before `START`; back-to-back consecutive jobs (`coproc_coverage`, `per_instance=1`). |
| `cg_dma_*` (block, 19 groups, 322 bins) | `cg_dma_regs` (3 ch × 8 regs × R/W, 12 `WSTRB` masks, unaligned `addr[1:0]`), `cg_dma_slverr` (R/W × `ch=3`/upper), `cg_dma_busy_wr` (3 ch × 7 regs + ignored `START`), `cg_dma_w1c`, `cg_dma_w1c_race` (same-cycle `DONE`/`ERR` vs W1C), `cg_dma_cfg` (3D counts, `LEN`, odd 8 B, `STRIDE1` relation, `STRIDE2`, unaligned `addr[3:0]`, 4 KiB, concurrency, `IRQ_EN`), `cg_dma_axi` (burst len, `OKAY`/`SLVERR`/`DECERR`, 4 KiB splits & remainder), `cg_dma_rd_err_pos` (single/first/mid/last/all), `cg_dma_arb`, `cg_dma_r_interleave`, `cg_dma_stream_ab`, `cg_dma_stream_c`, `cg_dma_fifo` (empty/partial/full & idle/push/pop/pushpop), `cg_dma_odd_pop`, `cg_dma_irq_ctrl`, `cg_dma_irq_events` (multi-ch & dynamic `IRQ_EN` toggle), `cg_dma_lifecycle` (back-to-back & `ch × {SLVERR, DECERR}` recovery), `cg_dma_reset` (every active FSM state), `cg_dma_matmul` (`dma_coverage`). |
| `cg_dma_cfg`, `cg_dma_axi`, `cg_dma_ctrl`, `cg_dma_misc`, `cg_dma_slverr` (SoC) | channel (`0..2`), `CNT1`/`CNT2` (`0, 1, 2–4, >=5`), `STRIDE1`/`STRIDE2` (`0, >0`), `LEN` (`0, 1–64, 65–256, 257–1024, >1024`), 4 KiB crossing & burst splits, burst length (`1, 2–8, 9–15, 16`), simultaneous channels, `ch × DECERR`, `ch × IRQ_EN × {DONE, ERR}`, `BUSY` write attempts, DMA register `SLVERR`, Core×DMA bank overlap (`top_dma_scoreboard`). |
| `cg_bus` | core target (`D-TCM, L2, Timer, DMA, Coproc, GPIO, DECERR, Unmapped`) × `we` and × size (`1, 2, 4`); response (`OKAY, err`) per target; consecutive target transitions (`dtcm<->l2`, `dtcm<->periph`, `l2<->periph`, `periph<->periph`) (`top_route_scoreboard`). |
| `cg_irq` (core & SoC) | Core (`core_coverage`): line taken (`timer, external, both`) and interrupted instruction kind. SoC (`top_irq_monitor`): line taken, both pending (`MEI > MTI`), pending-to-taken cycles (`0–1, 2–4, >=5`), blocked by access in flight, masked rises per source, and `MRET` immediate re-entry. |
| `cg_gpio`, `cg_gpio_strb` | `GPIO_OUT`/`GPIO_IN` R/W, `SLVERR` on `GPIO_IN` write and bad offsets, all 7 legal `WSTRB` patterns, loopback vs external stimulus (`top_gpio_monitor`). |
| `cg_sys` | each `soc_*` program + generic programs; polling vs interrupt; watchdog fired; concurrent Core×DMA L2 traffic; jobs per run (`0, 1, >=2`); DMA error triggered; mid-run reset recovered; external GPIO stimulus; multi-dimension back-to-back; simultaneous IRQs; clock ratio profile (`<=0.35`, `fast`, `equal`, `slow`, `>=2.50`) (`top_coverage`). |

Code coverage (block, branch, expression, FSM and toggle) is configured via block/system `.ccf` files ([`core.ccf`](../../verif/uvm/core/core.ccf), [`coproc.ccf`](../../verif/uvm/coproc/coproc.ccf), [`dma.ccf`](../../verif/uvm/dma/dma.ccf), [`top.ccf`](../../verif/uvm/top/top.ccf)) and merged in IMC by [`scripts/sim/cov_merge.py`](../../scripts/sim/cov_merge.py) into `build/cov/<sim>/<block>/<tier>/` (`make regress BLOCK=<block> TIER=<tier> COV=1`, `make arch-test COV=1`). Key coverage configuration rules and justified exclusions:

- **In-house RTL focus:** code coverage is enabled strictly on the project's RTL modules (`soc_top`, `rv32_*`, `coproc_*`, `dma_*`, `bus_*`, `mem_*`, `periph_*`, `prim_*`).
- **Parameterized RTL modules:** `set_parameterized_module_coverage -all_parameters` is enabled so type-parameterized modules (`dma_top`, `dma_regs`, `periph_timer`, `periph_gpio`) are scored rather than skipped by Xcelium's default.
- **Justified exclusions:** third-party PULP IP (`vendor/axi`, `vendor/common_cells`), simulation-only tracer `rv32_rvfi`, testbench modules/interfaces and bound SVA modules are excluded from code coverage (`-betf`) per [Section 1.3.3](#133-out-of-scope-non-functional-requirements); assertion scoring (`-s`) is enabled on all in-house RTL, bound SVAs and UVM bus interfaces (while `vendor/` assertions remain active as runtime checkers). No `.vRefine` exclusion files are used for `core`, `coproc`, `dma` or `top`; raw IMC metrics are reported directly, with structurally unreachable items documented in the block summaries below.
- **IMC outputs:** each merge writes `merged/`, `summary.txt`, `dut_summary.txt` (cumulative summary of `tb_top.dut`, `tb_dma.dut`, `tb_coproc.dut`, `tb_core.dut` or `tb_rv32_core_cosim.dut`, their submodules and `uvm_test_top.env`), `functional.txt`, `uncovered.txt`, `assertions.txt` and `html/` under `build/cov/<sim>/<block>/<tier>/`. All regression `.list` files enforce fixed integer seeds (no `SEED=random`).
- **Measured `core` result (`COV=1`, no `.vRefine`, v0.7):**
  - `core/arch` (`SIM=xrun COV=1`, **84/84 pass**, 536 365 retired insns): `tb_rv32_core_cosim.dut` achieves **97.38% Block** (372/382), **96.73% Branch** (296/306), **99.27% Expression** (136/137), **89.28% Toggle** (5138/5755), with `u_csr` (67/67) and `u_alu` (20/20) at **100.00%** (only the 8 zero-wait `freeze_i` blocks plus 2 defensive `default: ;` arms remain).
  - `core/uvm` (`COV=1`, `UVM=core` **127/127 pass** alone, after fixing soft-constraint overrides in `obi_seq_lib.svh` and `irq_seq_lib.svh`): `tb_core.dut` achieves **98.43% Block** (376/382), **98.04% Branch** (300/306), **99.27% Expression** (136/137), **86.85% Toggle** (4998/5755), **100.00% Assertion** (`7/7`: `obi_if_i` 6/6, `rvfi_if_i` 1/1, 0 failures), and **79.53% Functional** (307/386 bins, avg **96.24%**: `cg_branch` 20/20, `cg_trap` 7/7, `cg_irq` 10/10, `cg_obi` 53/53 all at 100%; `cg_instr` 47/48 missing only `I_WFI`, `cg_hazard` 79/98, `cg_csr` 91/150 with `cp_addr` 20/22 missing `mip` and `marchid` — all 5 Priv 1.12 CSR bins at 100%).
  - **Unified `core/uvm` IMC DB (`core_pc` + `UVM=core` + integrated `ARCH_TEST=1`, `tb_rv32_core_cosim.dut` → `tb_core.dut`):** **99.48% Block** (380/382), **99.35% Branch** (304/306), **100.00% Expression** (137/137), **90.30% Toggle** (5197/5755). The sole 2 uncovered blocks/branches are defensive `default: ;` arms on exhaustive 8-of-8 3-bit `funct3` cases (`rv32_decoder.sv:126,144`).
- **Measured `coproc/uvm` result (`COV=1`, 15/15 pass, fixed seeds, no `.vRefine`, v0.7):** `tb_coproc.dut` achieves **99.50% Block** (998/1003; `u_regs` 58/58 = 100.00%, `u_core` 937/942 = 99.47%), **99.60% Branch** (742/745), **100.00% Expression** (15/15), **100.00% FSM** (13/13), **98.67% Toggle** (16064/16280), **100.00% DUT Assertion** (2/2, 0 failures), and **97.67% Functional** (42/43 bins across `cg_cop_cfg` and `cg_cop_flow`).
- **Measured `dma/uvm` result (`COV=1`, 18/18 pass, fixed seeds, no `.vRefine`, v0.5 / re-verified v0.7):** `tb_dma.dut` achieves **99.72% Block** (361/362; the sole uncovered item is the unreachable `default: rd_data = '0;` in `dma_regs.sv:195`), **99.67% Branch** (303/304), **100.00% Expression** (50/50), **100.00% FSM** (71/71), **82.47% Toggle** (4621/5603; 90.5–92.8% on `dma_top`/`dma_regs`/`dma_rd_ch`/`dma_wr_ch`), **100.00% DMA SVA Assertion** (49/49; `tb_dma` total 67/70 = 95.71%, with the 3 uncovered items being structurally unreachable bus-interface holds `axil.ar_hold`, `axi.r_hold`, `axi.b_hold`, 0 failures), and **100.00% Functional** (322/322 bins across 19 covergroups, 0 exclusions). Pre-fix `dma/smoke` caught 3 real RTL bugs subsequently resolved in v0.5: (1) `dma_regs.sv:115` `start_acc` priority over `ch_done_i`/`ch_err_i` hanging `BUSY` on zero-length starts, (2) `dma_rd_ch.sv:110` dropping `tvalid_o` under `tready_i=0` on `RdWaitR → RdErrDone`, and (3) `dma_wr_ch.sv:111` consuming excess C-stream beats past transfer length during `WrWaitB`.
- **Measured `top/uvm` result (`COV=1`, 69/69 pass incl. `tb_bus_dma_coproc`, no `.vRefine`, v0.6):** `tb_top.dut` achieves **98.21% Block** (1923/1958; `u_itcm` is 21/30 because its write path is tied off as read-only), **98.18% Branch** (1456/1483), **98.71% Expression** (229/232), **95.24% FSM** (80/84; `u_coproc` 13/13 = 100.00%, `u_dma` 67/71 = 94.37% — the 4 uncovered DMA FSM transitions in `soc_top`, 1 each in `u_ch_a`/`u_ch_b` and 2 in `u_ch_c`, are all verified at block level in `dma/uvm` at 71/71 = 100.00%), **86.74% Toggle** (30607/35285; `gen_l2[0]` 89.46%, `gen_l2[1]` 89.55%, `u_coproc` 97.85%, `u_dtcm` 99.01%), **94.00% DUT Assertion** (`47/50` in `tb_top.dut` incl. `u_dma` `7/7`; `102/132` = `77.27%` in `tb_top`; `109/142` = `76.76%` merged with `tb_bus_dma_coproc`, **0 failures** — the 33 uncovered items are structurally unreachable checks: read-only `u_itcm.u_ram.known_be`, 0-wait D-TCM grant holds, single-outstanding/spill-register bus holds and `l2_axi[*]::b_hold`), and **100.00% Functional** (**321/321 covergroup bins**, 14/14 covergroups at 100%, 0 exclusions, 0 uncovered — including all 3 `cg_dma_cfg::{cp_len,cp_cnt1,cp_cnt2}::zero` bins and the explicit `ProgDmaZeroLen` bin).
- **Measured `soc_top` synthesis, STA and `top/gls` (`CORNER=slow`, 10 ns, v0.6; re-run in v0.8 on the current RTL with the same synthesis numbers, STA +0.002 ns `slow` / +2.852 ns `typical`, `top/gls` 15/15):** Genus synthesis closes timing with **+0.001 ns slack** (`1 722 972.6 µm²`, `1 494 384.1 µm²` in 16 OpenRAM macros, `62 600` cells, `17 437` flip-flops, `352` clock gates, **0 latches**; `check_design` clean); `make sta` confirms **+0.001 ns slack / 0.000 ns TNS** (only OpenRAM's analytical `0.8 fF` `max_capacitance` on `u_macro/dout0[*]`). Adding an IEEE 1364 `specify` block (`DELAY = 0`) to `sram_sp_2048x32_m8.v` enables clean SDF back-annotation (0 `SDFNSB` warnings), and `make regress BLOCK=top TIER=gls JOBS=4` passes **15/15 runs** (8 zero-delay + 7 `SDF=1` at 10 ns, incl. `soc_dma_zero_len_test`, `soc_dma_err_test` and `soc_dma_3d_test`) with **0 SDF timing violations**.

### 2.4 Summary of planned tests

<a id="tab-tests"></a>
**Table 7 —** Test list and traceability to features.

| Test | Name | Stimulus | Features covered | Where (regression) |
|------|------|----------|------------------|--------------------|
| **Unit** | | | | |
| T01 | `core_units` | E1 | existing `tb_rv32_*` testbenches and `core_pc` UVM | `core/unit` (`# [tb]`), `core/uvm` (`# [pc]`) |
| T02 | `coproc_units` | E1, E4 | `coproc_mac`, `coproc_pe`, `coproc_skew`, `coproc_pe_array`; basis for COP-03, COP-04 | `tb_coproc_pe_array`, `coproc/unit` |
| **Core** | | | | |
| T03 | `core_smoke` | E1 | CORE-01, CORE-04 | `tb_rv32_core`, `core/unit` (`@smoke`) |
| T04 | `core_riscv_tests` | E2 | CORE-04 to CORE-08, CORE-18 | the `sw/tests` programs against Spike (`core/unit` `# [cosim]`, `core/uvm` `# [sw]`) |
| T05 | `core_arch_test` | E2 | CORE-04 to CORE-07, CORE-18, CORE-22 | `core/arch` (`make arch-test`) and integrated in `core/uvm` (`# [arch]`): **84/84 pass** |
| T06 | `core_rand_isa` | E3 | CORE-04, CORE-05, CORE-08, CORE-09, CORE-11 | `SW=random<seed>` (`core/unit`, `core/uvm`), `SW=rdv-*` (`core/uvm` `# [rdv]`) |
| T07 | `core_rand_pipeline` | E3, E4 | CORE-09 to CORE-13, CORE-15 | wait states in `core/unit` (`# [waits]`) and `core/uvm` (`core_stall_test`, `core_pc`) |
| T08 | `core_traps` | E1, E6 | CORE-03, CORE-07, CORE-16 to CORE-19 | `trap` (`core/unit`, `core/uvm`), `core_buserr_test`, ACT4 `Exceptions`/`Sm`, `soc_faults_test` |
| T09 | `core_irq` | E1, E4 | CORE-20 to CORE-22 | `core/uvm` (`core_irq_test`, `core_rand_test`), ACT4 `InterruptsSm` (CLINT + IRQ gen in `tb_rv32_core_cosim`), `soc_timer_test`, `soc_matmul_irq_test` |
| T10 | `core_csr_counters` | E1 | CORE-06, CORE-23 | `csr` (`core/unit`, `core/uvm`, incl. Priv 1.12 CSRs), ACT4 `Zicsr`/`Sm` |
| T11 | `core_obi_stress` | E4, E6 | CORE-02, CORE-13, CORE-15, CORE-17 | wait states (`core/unit`) and `core/uvm` (`core_stall_test`, `core_buserr_test`, `core_rand_test`) |
| T12 | `core_perf` | E1 | CORE-14 | pending |
| **Coprocessor** | | | | |
| T13 | `cop_regs` | E1, E4 | COP-01, COP-02 | `coproc_regs_test`, `coproc/uvm` |
| T14 | `cop_matmul_directed` | E1 | COP-03 to COP-05 | `coproc_matmul_directed_test`, `coproc/uvm` (incl. `+BIG_K`) |
| T15 | `cop_matmul_rand` | E4 | COP-03, COP-06, COP-07 | `coproc_matmul_rand_test`, `coproc/uvm` |
| T16 | `cop_cdc` | E4 | COP-08 | `coproc_cdc_test`, `coproc/uvm` |
| T17 | `cop_reset_negative` | E6 | COP-09, COP-10 | `coproc_reset_test`, `coproc/uvm` (COP-10 waits for point P1) |
| T18 | `cop_perf` | E1 | COP-11 | pending; on the SoC `soc_matmul` reports the cycles of each job |
| **DMA** (`verif/uvm/dma` & `verif/unit/dma`) | | | | |
| T19 | `dma_regs` | E1, E4 | DMA-01, DMA-06 | `dma_regs_test` (`dma/uvm`, `dma/gls`), `tb_dma_regs` (`dma/unit`) |
| T19b | `dma_zero_len` | E1, E6 | DMA-08, DMA-01, DMA-06 | `dma_zero_len_test` (`dma/uvm`, `dma/gls`) |
| T20 | `dma_addr_bursts` | E1, E4 | DMA-02, DMA-03 | `dma_addr_4k_test` (`dma/uvm`, `dma/gls`), `tb_dma_addr_gen`, `tb_dma_top` (`dma/unit`) |
| T21 | `dma_streams` | E1, E4 | DMA-04, DMA-08, DMA-10 | `dma_streams_test` (`dma/uvm`, `dma/gls`), `tb_dma_top` (`dma/unit`) |
| T21b | `dma_arb_concurrent` | E1, E4 | DMA-03, DMA-06, DMA-10 | `dma_arb_concurrent_test` (`dma/uvm`) |
| T22 | `dma_errors` | E6 | DMA-05, DMA-06 | `dma_err_test` (`dma/uvm`, `dma/gls`), `tb_dma_top` (`dma/unit`), `tb_bus_dma_coproc` (`top/unit`) |
| T23 | `dma_coproc_pair` | E4 | DMA-07, COP-03 (DMA and coprocessor together) | `tb_dma_coproc` (`dma/unit`), `tb_bus_dma_coproc` (`top/unit`) |
| T23b | `dma_matmul_pattern` | E1 | DMA-07, DMA-08 | `dma_matmul_pattern_test` (`dma/uvm`, `dma/gls`) |
| T23c | `dma_rand` | E4, E6 | DMA-01 to DMA-10 | `dma_rand_test` (`+JOBS`, `+RAND_ZERO=1`; `dma/uvm`, `dma/gls`) |
| T23d | `dma_reset` | E1, E6 | DMA-09 | `dma_reset_test` (`dma/uvm`) |
| **Buses and peripherals** | | | | |
| T24 | `bus_decode_bridges` | E1, E6 | BUS-01 to BUS-03, BUS-06 | `tb_soc_pkg`, `tb_bus_obi2axi`, `tb_bus_top`, `tb_mem_*` (`bus/unit`, `mem/unit`); `soc_faults_test` |
| T25 | `bus_xbar_rand` | E4 | BUS-04 | `tb_bus_axi_xbar`, `bus/unit` |
| T26 | `timer` | E1 | TMR-01, TMR-02 | `tb_periph_timer`, `periph/unit`; `soc_timer_test` |
| T26b | `gpio` | E1 | GPIO-01 to GPIO-03 | `tb_periph_gpio`, `periph/unit`; `soc_gpio_test` |
| **System** (`verif/uvm/top`) | | | | |
| T27 | `soc_boot` | E5 | SYS-01, BUS-05, SYS-08 | `soc_boot_test` (and `+BOOT_TRAP`), `top/uvm`, `top/gls` |
| T28 | `soc_matmul_poll` | E5 | SYS-02 | `soc_matmul_poll_test`, `top/uvm`, `top/gls` |
| T29 | `soc_matmul_irq` | E5 | SYS-03, DMA-06, CORE-20 | `soc_matmul_irq_test`, `top/uvm`, `top/gls` |
| T30 | `soc_watchdog` | E5, E6 | SYS-04, TMR-02 | `soc_watchdog_test`, `top/uvm` |
| T31 | `soc_concurrent` | E5, E4 | SYS-05, BUS-04 | `soc_concurrent_test`, `top/uvm` |
| T32 | `soc_cosim` | E5 | SYS-06, G7 | `soc_cosim_test` over every `sw/tests` program, `top/uvm` (`# [cosim]`); lock-step also runs in every system test |
| T33 | `netlist_gls` | — | SYS-07 | `top/gls`, `core/gls`, `coproc/gls`, `dma/gls`; STA in `syn/` |
| T34 | `soc_faults` | E5, E6 | BUS-01, BUS-03, CORE-17, CORE-18 | `soc_faults_test`, `top/uvm` |
| T35 | `soc_timer`, `soc_gpio` | E5 | TMR-01, TMR-02, CORE-20, GPIO-01 to GPIO-03 | `soc_timer_test`, `soc_gpio_test`, `top/uvm` |
| T36 | `soc_dma_err` | E5, E6 | SYS-09, DMA-05, DMA-06 | `soc_dma_err_test`, `top/uvm`, `top/gls` |
| T37 | `soc_dma_3d` | E5, E6 | SYS-13, DMA-01 to DMA-03, DMA-06 | `soc_dma_3d_test`, `top/uvm`, `top/gls` |
| T37b | `soc_dma_zero_len` | E5, E6 | SYS-13, DMA-01, DMA-02, DMA-08 | `soc_dma_zero_len_test`, `top/uvm`, `top/gls` *(fixed in v0.5 via `rtl/dma/dma_regs.sv:115`)* |
| T38 | `soc_bus_stress` | E5, E6 | SYS-13, BUS-01 to BUS-03, COP-01 | `soc_bus_stress_test`, `top/uvm` |
| T39 | `soc_irq_stress` | E5 | SYS-11, CORE-20 to CORE-22, TMR-02, DMA-06 | `soc_irq_stress_test`, `top/uvm` |
| T40 | `soc_cop_stress` | E5, E4 | SYS-12, COP-02 to COP-08 | `soc_cop_stress_test` (`+ACC_PERIOD=2.5/10/40`, `+BIG_K`), `top/uvm` |
| T41 | `soc_reset` | E5, E6 | SYS-10, COP-09, CORE-01 | `soc_reset_test` (`+RST_DELAY`), `top/uvm`, `top/gls` |
| T42 | `soc_gpio_ext` | E5, E4 | SYS-14, GPIO-01, GPIO-02 | `soc_gpio_ext_test` (`top_gpio_ext_stim`), `top/uvm`, `top/gls` |
| T43 | `soc_openram45` | E5 | SYS-15, BUS-06 | `soc_boot_test`, `soc_matmul_irq_test`, `soc_dma_3d_test` with `MEM_TECH=openram45`, `top/uvm` (`# [openram]`) |
| T44 | `soc_l2_bank_stress` | E5, E4 | SYS-13, BUS-04 | `soc_l2_bank_stress_test` (cross-bank DMA split reads A∈Bank0/B∈Bank1 & mirror, all-in-Bank0 and all-in-Bank1 R/W collisions), `top/uvm` |

`<block>/<tier>` is `verif/regress/<block>/<tier>.list` (`unit` default, `uvm`, `gls`, `core/arch`, plus virtual `TIER=smoke` via inline `@smoke` tags; fixed seeds only), run with `make regress BLOCK=<block> TIER=<tier> [TAGS=...]`.

---

## 3. Preliminary schedule

10-week schedule starting on 16/11/2026, not counting the break from 21/12/2026 to 01/01/2027. *Status at v0.7 (06/12/2026):* the RTL of every block and `soc_top` is complete; regressions are unified per block (`BLOCK=` required) under `unit` (default), `uvm`, `gls`, `core/arch` and virtual `@smoke` tiers with fixed integer seeds (`SEED=random` rejected in `.list` files). `rv32_core` passes **84/84 `riscv-arch-test` ACT4** (T05 closed, `core/arch` and integrated in `core/uvm`) and **132/132 `core/uvm`** (215 merged runs: **99.48% Block 380/382, 99.35% Branch 304/306, 100.00% Expr 137/137, 90.30% Toggle, 100.00% Assertion 7/7, 79.53% Functional 307/386**, no `.vRefine`); `coproc_top` passes **15/15 `coproc/uvm`** (`coproc.ccf`: **99.50% Block, 99.60% Branch, 100.00% Expr, 100.00% FSM, 100.00% DUT Assertion, 97.67% Functional 42/43**); `dma_top` ([`verif/uvm/dma`](../../verif/uvm/dma/README.md)) passes **18/18 `dma/uvm`** (`dma.ccf`, 9 tests T19–T23d, 19 covergroups / 322 bins, 49 DMA SVAs) with **99.72% Block / 99.67% Branch / 100.00% Expression / 100.00% FSM / 100.00% DMA SVA / 100.00% Functional** (all 3 RTL bugs from v0.5 fixed and verified). At system level, `verif/uvm/top` provides 19 tests (T27–T44 incl. T37b), 14 covergroups (321 bins), Spike lock-step co-simulation and `top.ccf` (no `.vRefine`), passing `top/uvm` (**69/69** incl. `tb_bus_dma_coproc`, `COV=1`) with **98.21% Block / 98.18% Branch / 98.71% Expression / 95.24% FSM / 94.00% DUT Assertion (47/50; 109/142 total, 0 failures) / 100.00% Functional (321/321)**, plus slow-corner 10 ns synthesis/STA (**+0.001 ns slack**, 0 latches) and **15/15 `top/gls`** (8 zero-delay + 7 `SDF=1`, **0 timing violations**). *Status at v0.8 (12/12/2026):* every netlist re-synthesized on the current RTL and every gate-level list passing on it (`core` 2/2, `coproc` 4/4, `dma` 7/7, `top` 15/15); the systolic array synthesized in three physical configurations. Remaining project-wide items are the core functional coverage holes (`cg_hazard`, `cg_csr`), optional block-level performance tests T12/T18, and optional SPICE characterization (`make openram-char`) of `sram_sp_2048x32_m8` for SS-corner macro timing. Milestones M1 to M4 correspond to project versions v0.2 to v0.4.

<a id="fig-gantt"></a>
**Figure 3 —** Preliminary schedule (W1 = week of 16/11/2026; "Break" = year-end break).

![schedule-gantt](../figures/schedule-gantt.svg)

<a id="tab-stages"></a>
**Table 8 —** Stages, dates and deliverables.

| Week | Period | Activities and deliverables | Status |
|------|--------|-----------------------------|--------|
| W1 | 16/11 – 20/11 | VP review with the advisor and the team; open decisions (P1–P12); lint of all RTL. | Done *(except P1 / COP-10)* |
| W1–W2 | 16/11 – 27/11 | `verif/uvm` structure, Makefile and `xrun` scripts, OBI, AXI4, AXI4-Lite and AXI4-Stream agents, core RVFI tracer (`rv32_rvfi.sv`). | Done |
| W2–W3 | 23/11 – 04/12 | Spike co-simulation and `sw/tests` on the core. **M1 (v0.2):** directed programs passing in co-simulation. | Done |
| W3–W5 | 30/11 – 18/12 | Coprocessor UVM environment, RAL, C++ DPI-C golden model, tests T13–T17 (`coproc/uvm`, `coproc.ccf`). **M2:** coprocessor with 0 mismatches. | Done *(T18 perf pending)* |
| W3–W7 | 30/11 – 15/01 | Core: `riscv-arch-test` ACT4 (84/84 vs. Sail), `riscv-dv`, traps, interrupts, OBI wait states; unified `core/uvm` IMC coverage. | Done *(T12 perf pending)* |
| W6–W8 | 04/01 – 22/01 | DMA UVM (`dma/uvm`, T19–T23d), buses, memories, timer and GPIO. **M3 (v0.3):** DMA and coprocessor passing together (T23). | Done |
| W8–W9 | 18/01 – 29/01 | `soc_top` with `sw/tests` (T27–T44). **M4 (v0.4):** end-to-end matmul by polling and by interrupt. | Done |
| W8–W10 | 18/01 – 05/02 | Raw IMC coverage merges, hole closure, CDC, STA and gate-level simulation with SDF (no LEC tool, see G10). | Done |
| W10 | 01/02 – 05/02 | Final verification report (results, coverage, bugs). **M5:** sign-off according to [Table 3](#tab-targets). | Pending |

---

## References

1. A. Piziali. *Functional Verification Coverage Measurement and Analysis*. Springer, 2004.
2. J. Bergeron, E. Cerny, A. Hunter, A. Nightingale. *Verification Methodology Manual for SystemVerilog*. Springer, 2005.
3. Accellera. *Universal Verification Methodology (UVM) 1.2 User's Guide*, 2015; IEEE Std 1800.2-2020.
4. RISC-V International. *The RISC-V Instruction Set Manual, Volume I: Unprivileged ISA* and *Volume II: Privileged Architecture*.
5. H. T. Kung. Why systolic architectures? *IEEE Computer*, 15(1), 1982.
6. Arm. *AMBA AXI and ACE Protocol Specification* and *AMBA AXI4-Stream Protocol Specification*.
7. OpenHW Group. *OBI (Open Bus Interface) Specification*.
