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
| [Core](rtl/core/README.md) | Instructions, CSRs, traps, ports |
| [DMA](rtl/dma/README.md) | Channels, registers, ports |
| [Coprocessor](rtl/coproc/README.md) | Operation, matrix layout, registers, ports |
| [Timer](rtl/periph/README.md) | Registers |
| [Software](sw/README.md) | Toolchain, boot, matrix multiplication sequence from the core |

Diagrams are in [`docs/figures/`](docs/README.md#figures).

## Milestones

| Milestone | Scope | Status |
|---|---|---|
| `v0.1.0` | Specification: memory map, interfaces, register maps, core instructions and CSRs | In progress |
| `v0.2.0` | RV32I core passes `riscv-tests` in simulation | Planned |
| `v0.3.0` | DMA and coprocessor verified at block level (UVM) | Planned |
| `v0.4.0` | Integrated SoC runs matrix multiplications in simulation | Planned |
| `v0.5.0` | ASIC synthesis: area and maximum frequency | Planned |

## Repository layout

| Directory | Contents |
|---|---|
| [`rtl/`](rtl/README.md) | Synthesizable SystemVerilog and the block specifications: core, coprocessor, DMA, interconnect, memories, timer, SoC top |
| [`vendor/`](vendor/README.md) | Third-party IP, unmodified (git submodules) |
| [`verif/`](verif/README.md) | UVM environments, unit testbenches, reference models, assertions, regression lists |
| [`sw/`](sw/README.md) | RISC-V programs that run on the core (tests, matmul kernels) |
| [`syn/`](syn/README.md) | ASIC synthesis inputs: timing constraints, flow scripts |
| [`docs/`](docs/README.md) | Verification plan, guides, figures |
| [`scripts/`](scripts/README.md) | Tool wrappers and helper utilities |
| `build/` | All generated output (git-ignored, created on demand) |

## Quick start

```bash
git clone --recurse-submodules git@github.com:Felipe-Freire/riscv32-ext-coprocessor.git
cd riscv32-ext-coprocessor
source scripts/setup.sh   # exports PROJ_ROOT (and activates .venv once it exists)
make venv riscv-tools     # .venv: Python, conda EDA tools, RISC-V GCC and Spike, no root
make freepdk45            # FreePDK45 views, for synthesis, STA and gate level
make regress JOBS=4       # the smoke tier of every block
make help                 # list available targets
```

A new machine, step by step, with the checks and the usual problems:
[`docs/guides/setup.md`](docs/guides/setup.md).

### Prerequisites

| Tool | Purpose |
|---|---|
| Cadence Xcelium (`xrun`) | Simulation: directed, UVM and gate level ([`scripts/`](scripts/README.md)) |
| `g++` 10 or newer | Building Spike and the co-simulation library; the RISC-V GCC and Spike themselves come from `make riscv-tools`, into `.venv/riscv` |
| Cadence Genus (`genus`) | Synthesis and STA in [`syn/`](syn/README.md): FreePDK45 with the NanGate cells (`make freepdk45`), or GPDK045 |
| Python 3.9 or newer, `curl`, `flock` | Flow scripts; `make venv` builds `.venv` with the packages of [`requirements.txt`](requirements.txt) and the tools of [`eda-tools.yml`](eda-tools.yml): Boost and `dtc` for Spike, Verilator, and OpenRAM, ngspice and KLayout, only to regenerate the SRAM macros (`make openram`), whose views are in git. No root needed |

## Documentation

Start at the [documentation index](docs/README.md).

## License

To be defined.
