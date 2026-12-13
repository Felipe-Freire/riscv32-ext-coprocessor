# riscv32-ext-coprocessor

Design and RTL implementation of a RISC-V SoC for an ASIC: an in-house RV32I core and a
systolic-array matrix multiplication coprocessor. The core configures the coprocessor and a DMA
through memory-mapped registers, and the DMA streams the matrices between the L2 SRAM and the array.

![SoC top-level block diagram](docs/figures/soc-top-level.svg)

## Specification

Each part of the design is specified in the README next to its RTL:

| Topic | Contents |
|---|---|
| [SoC](rtl/top/README.md) | Memory map, matrix buffers in L2, interrupts, clocks, interfaces between blocks |
| [Core](rtl/core/README.md) | RV32I + Zicsr (Priv 1.12) instructions, CSRs, traps, ports, RVFI tracer |
| [DMA](rtl/dma/README.md) | 3D channels, registers, zero-length/odd-row behavior, ports |
| [Coprocessor](rtl/coproc/README.md) | 8×8 systolic array, CDC (`clk_acc_i`), matrix layout, registers, ports |
| [Interconnect](rtl/bus/README.md) | Address decoding, OBI→AXI4 / AXI4-Lite bridges, crossbars, latency & timing |
| [Memories](rtl/mem/README.md) | Boot ROM, I-TCM, D-TCM, 2×32 KiB L2 SRAM banks |
| [Primitives](rtl/prim/README.md) | Technology-independent wrappers (`prim_ram_1p`, `prim_flop_2sync`, `prim_rst_sync`) & `MEM_TECH` |
| [Peripherals](rtl/periph/README.md) | Machine timer (`mtime`/`mtimecmp`) and 32-bit GPIO registers |
| [Software](sw/README.md) | Toolchain, boot, `sw/tests`, matrix multiplication sequence from the core |

Diagrams are in [`docs/figures/`](docs/README.md#figures).

## Milestones

| Milestone | Scope | Status |
|---|---|---|
| `v0.1.0` | Specification: memory map, interfaces, register maps, core instructions and CSRs | Done |
| `v0.2.0` | RV32I + Zicsr (Priv 1.12) core verified vs. Spike (`core/uvm` 132/132) and `riscv-arch-test` ACT4 (84/84 vs. Sail) | Done |
| `v0.3.0` | Coprocessor (`coproc/uvm` 15/15) and DMA (`dma/uvm` 18/18, 100% functional) verified at block level (UVM + IMC) | Done |
| `v0.4.0` | Integrated `soc_top` verified in lock-step with Spike (`top/uvm`, 100% functional, 19 tests T27–T44) | Done |
| `v0.5.0` | ASIC synthesis & STA (FreePDK45 + 16 OpenRAM macros, `slow` 10 ns, `+0.001 ns`, 0 latches), SDF GLS (`core` 2/2, `coproc` 4/4, `dma` 7/7, `top` 15/15) and three systolic-array configurations ([reports](docs/reports/README.md)) | Done |

Full metrics and test traceability are in the [verification plan](docs/verif/verification-plan.md).

## Repository layout

| Directory | Contents |
|---|---|
| [`rtl/`](rtl/README.md) | Synthesizable SystemVerilog, block registry ([`blocks.mk`](rtl/blocks.mk)) and block specifications: core, coprocessor, DMA, interconnect, memories, timer, GPIO, SoC top |
| [`vendor/`](vendor/README.md) | Third-party IP & verification tools, unmodified (git submodules: PULP `axi`/`common_cells`/`common_verification`, Spike, `riscv-arch-test`, `riscv-dv`) |
| [`verif/`](verif/README.md) | UVM environments, unit testbenches, reference models, assertions, `riscv-arch-test` (ACT4), `riscv-dv`, regression lists |
| [`sw/`](sw/README.md) | RISC-V programs (`sw/tests`), Boot ROM (`boot/`), matrix multiplication kernels |
| [`syn/`](syn/README.md) | ASIC synthesis & STA scripts (Genus), constraints, FreePDK45 / OpenRAM45 views |
| [`docs/`](docs/README.md) | Verification plan, setup guide, diagrams, synthesis reports, PDF figures for the slides |
| [`scripts/`](scripts/README.md) | Shell activation ([`env.sh`](scripts/env.sh)), RISC-V installer ([`install_riscv_tools.sh`](scripts/install_riscv_tools.sh)), simulation/regression/IMC flows, CLI help ([`help.mk`](scripts/help.mk)) |
| `build/` | All generated output (git-ignored, created on demand) |

## Quick start

```bash
git clone --recurse-submodules git@github.com:Felipe-Freire/riscv32-ext-coprocessor.git
cd riscv32-ext-coprocessor
source scripts/env.sh                          # exports PROJ_ROOT, activates .venv, adds eda/riscv to PATH
make venv riscv-tools                          # .venv: Python, conda EDA, GCC 15, Spike, mise/udb & Sail (no root)
make freepdk45                                 # FreePDK45 views, for synthesis, STA and gate level
make regress BLOCK=core TIER=uvm COV=1 JOBS=8  # core UVM + integrated riscv-arch-test (1 IMC DB)
make cov-report BLOCK=core TIER=uvm            # print merged IMC summary (raw metrics, no .vRefine)
make help                                      # compact overview (help-sim / help-syn / help-sw / help-all)
```

A new machine, step by step, with the checks and the usual problems:
[`docs/guides/setup.md`](docs/guides/setup.md).

### Prerequisites

| Tool | Purpose |
|---|---|
| Cadence Xcelium (`xrun`) & IMC (`imc`) | Simulation (directed, UVM, gate level with SDF) and coverage merge/reports ([`scripts/`](scripts/README.md)); Verilator (from `make venv`) handles directed unit TBs and standalone `arch-test` |
| `g++` 10 or newer (C++20) | Building Spike and the DPI-C co-simulation library; GCC 15, Spike, `mise`/`udb` and Sail 0.16 are installed by `make riscv-tools` into `.venv/riscv` |
| Cadence Genus (`genus`) | Synthesis and STA in [`syn/`](syn/README.md): FreePDK45 with the NanGate cells (`make freepdk45`), or GPDK045 |
| Python 3.9 or newer, `curl`, `flock` | Flow scripts; `make venv` builds `.venv` from [`requirements.txt`](requirements.txt) and [`eda-tools.yml`](eda-tools.yml) (Boost, `dtc`, Verilator, plus OpenRAM, ngspice and KLayout only to regenerate SRAM macros via `make openram`, and CairoSVG for the [PDF figures of the slides](docs/tools/README.md)). No root needed |

## Documentation

Start at the [documentation index](docs/README.md).

## License

To be defined.
