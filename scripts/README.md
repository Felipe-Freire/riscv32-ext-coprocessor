# Scripts

Tool wrappers and helper utilities. Day-to-day use goes through the top-level
[`Makefile`](../Makefile), which calls into this directory.

## Contents

| Path | Contents |
|---|---|
| [`env.sh`](env.sh) | Shell activation: `source scripts/env.sh` exports `PROJ_ROOT`, activates `.venv` and appends `.venv/eda/bin` and `.venv/riscv/bin` to `PATH` |
| [`install_riscv_tools.sh`](install_riscv_tools.sh) | RISC-V toolchain installer (called by `make riscv-tools`): xPack GCC 15, Spike, `mise`/`uv`/Ruby `udb` and Sail into `.venv/riscv` |
| [`help.mk`](help.mk) | Topic-scoped CLI help (`make help`, `help-sim`, `help-syn`, `help-sw`, `help-all`) |
| [`venv.mk`](venv.mk) | `make venv`: the environment of the project in `.venv` (git-ignored): the Python packages of [`requirements.txt`](../requirements.txt), and in `.venv/eda` the conda tools of [`eda-tools.yml`](../eda-tools.yml) (ngspice, KLayout), installed by a micromamba of fixed version and checksum |
| [`sim/sim.mk`](sim/sim.mk) | Simulator-agnostic `make sim`, `sim-list`, `regress` and Spike trace co-simulation dispatch |
| [`sim/xrun/`](sim/xrun/) | Xcelium flow: `sim.mk` (`sim`, `gls`, `cov`, `cov-report`) and `waves.tcl` |
| [`sim/verilator/`](sim/verilator/) | Verilator (`SIM=verilator`, directed testbenches only): `sim.mk`, and `run_act_elf.sh` for the [architectural tests](../verif/arch-test/README.md) |
| [`sim/check_sim.py`](sim/check_sim.py) | PASS/FAIL of one run: exit status and `*E`/`*F` messages (`$error`, `$fatal`, assertions), then the end marker (`PASS` line or UVM summary) |
| [`sim/arch_test.py`](sim/arch_test.py) | Runs the 84 `riscv-arch-test` (ACT4) ELFs on Verilator or Xcelium (with optional IMC coverage), standalone or integrated in `core/uvm.list` |
| [`sim/regress.py`](sim/regress.py) | Runs [regression lists](../verif/regress/) (`unit`, `uvm`, `gls`, `core/arch`, virtual `smoke` + `TAGS=`), rejects `=random` for reproducibility, and prints a PASS/FAIL table |
| [`sim/cov_merge.py`](sim/cov_merge.py) | Merges the coverage of xrun runs in IMC and writes the summary and HTML reports (`make regress COV=1`) |
| [`utils/openram_macro.py`](utils/openram_macro.py) | `make openram` and `make openram-char`: OpenRAM runs of an SRAM macro, one per corner and in parallel, then the checks of its views (DRC, LVS, `VERBOSE = 0`, equal areas) and their copy to `syn/tech/openram45/views/`, the one in git |
| [`utils/`](utils/) | Helpers: ELF→hex conversion, generators, log and coverage report parsers |

Synthesis and STA scripts live with their constraints in [`syn/`](../syn/README.md).

Every Python tool of the flows runs on the interpreter of `.venv` once `make venv` has built it, and
on the `python3` of `PATH` before that. The simulation scripts need only the standard library, so
they run either way; the tools of the venv (OpenRAM, ngspice and KLayout, for `make openram`) need
it, and their targets build it first. Edit `requirements.txt` (pip) or `eda-tools.yml` (conda) to
add a package: the next run rebuilds that part. Nothing is installed outside `.venv`, and nothing
needs root.

## Simulation

```bash
make sim-list                                         # testbenches, UVM tests, regression lists
make sim TB=tb_rv32_core                              # directed: verif/unit/<block>/<TB>.sv
make sim UVM=coproc TEST=coproc_matmul_rand_test SEED=random WAVES=1
make sim TB=tb_mem_l2_bank MEM_TECH=openram45         # on the OpenRAM macro models
make sim SW=sort                                      # program on the core and on Spike, compared
make sim UVM=top TEST=soc_program_test PROG=crc32     # a program on soc_top, Spike in lock-step
make gls TB=tb_rv32_core SDF=1                        # gate level, after make syn BLOCK=core
make regress BLOCK=dma JOBS=4                         # unit tier of a block (default)
make regress BLOCK=top TIER=smoke JOBS=4              # fast @smoke subset of a block
make regress BLOCK=top TIER=uvm COV=1 JOBS=4          # one block, full UVM suite + IMC merge
make regress BLOCK=core TIER=uvm COV=1 JOBS=8         # core UVM + integrated riscv-arch-test
make regress BLOCK=core TIER=unit SIM=verilator JOBS=8 # unit TBs + Spike cosim on Verilator
make regress BLOCK=core TIER=arch JOBS=8              # standalone riscv-arch-test (84 ELFs)
make sim TB=tb_rv32_alu SIM=verilator                 # any of the above on Verilator, directed only
```

`SIM` picks the simulator (`xrun` by default); the variables and the result are the same for all,
and `make regress SIM=verilator` passes it on to every run. Each run compiles and simulates in
`build/sim/<sim>/<run>/` (`xrun.log` or `sim.log`, `waves.shm`) and ends with a `[sim] PASS` or
`[sim] FAIL` line and the matching exit status. Verilator builds the model of a testbench once, in
`build/verilator/<TB>/`, and supports neither UVM, gate level, coverage, waves nor the GUI. The block of a testbench is its
directory under `verif/unit/`, or the first word of the UVM environment (`core_pc` → `core`); its
RTL file lists come from the block registry [`rtl/blocks.mk`](../rtl/blocks.mk), vendor IP included.
Simulation compiles with `` `define RVFI `` (gate level does not), which gives `rv32_core` its
retirement trace port. A UVM environment may add a `verif/uvm/<env>/<env>.mk` for what its runs
need (the core's builds and loads the Spike library). The memory primitives are the generic models unless `MEM_TECH=openram45` asks for the OpenRAM
macros, whose Verilog models then come in as a library (`-v`); a run with `MEM_TECH` set gets its
own directory, `build/sim/<run>_<mem_tech>/` ([`rtl/prim`](../rtl/prim/README.md#memory-technology-mem_tech)). At
gate level the RTL is replaced by the netlist of `make syn`, the block's packages and interfaces
(`*_pkg.sv`, `*_intf.sv`) and the models of the cells of the technology (`TECH`) and of the memory
macros of the synthesis, the cells compiled with their
`CELL_MODEL_DEFINES` (`TETRAMAX` for the NanGate cells of FreePDK45: without it their models drive
the reset pin of the flops back and hold it at X; see [`syn/tech/tech.mk`](../syn/tech/tech.mk)).
With `SDF=1`, synthesize at `CORNER=slow`: no hold is fixed before place and route, and at
`typical` a flop that drives another one directly (synchronizer stages, reset release) breaks its
hold or removal time ([`core/gls.list`](../verif/regress/core/gls.list)). The packages, interfaces
and include directories come from the block's lists, nested ones included
([`gls_pkgs.py`](sim/gls_pkgs.py)). A block can also have testbench-only file lists,
`SIM_FLIST_<block>` in the same table (verification IP such as `vendor/axi_sim.f`, or the RTL of
another block a testbench runs against). They are compiled after the design and before the
testbench, at RTL and gate level, and synthesis never reads them. A UVM environment can add a
`verif/uvm/<env>/<env>.mk` (the SoC one picks the program of each test, `PROG=`, and builds the
Spike co-simulation library). `make help` lists every variable.

### Regressions

One list per block and tier under `verif/regress/<block>/<tier>.list` (17 files total):

- `unit.list` *(default `TIER=unit`)* — directed unit testbenches (every block has one; `core/unit.list` also holds the Spike trace cosim runs tagged `[cosim]`).
- `uvm.list` — complete UVM suite for coverage closure (`coproc`, `core`, `dma`, `top`). On `core`, `uvm.list` also includes `ARCH_TEST=1` so `make regress BLOCK=core TIER=uvm COV=1` merges `core_pc`, `UVM=core` and all 84 `riscv-arch-test` ELFs into one database (`tb_rv32_core_cosim.dut` → `tb_core.dut`).
- `arch.list` *(core only)* — standalone `riscv-arch-test` (ACT4) compliance suite (`ARCH_TEST=1`).
- `gls.list` — gate-level netlist runs (`coproc`, `core`, `dma`, `top`, after `make syn CORNER=slow`).
- `TIER=smoke` *(virtual)* — filters lines tagged `@smoke` across `unit.list` and `uvm.list` with no separate `smoke.list` files (skips `UVM=` lines automatically on `SIM=verilator`).

`BLOCK=<block>` (or `LIST=<files>`) is always required — regressions run per block. Use `TAGS=<tag1,tag2>` to run a sub-section (`# [tag]` headers or inline `# @tag`), e.g. `TAGS=rdv` or `TAGS=cosim`. All seeds in `.list` files must be fixed integers — [`regress.py`](sim/regress.py) rejects any `VAR=random` token (such as `SEED=random`) to keep regressions reproducible across machines and simulators (`SEED=random` remains allowed only on manual `make sim` runs). Logs go to `build/regress/<sim>/<block>/<tier>/`.

With `COV=1` (Xcelium), [`cov_merge.py`](sim/cov_merge.py) merges passing runs in IMC per block (`-initial_model union_all`, plus `merge_config` projection for `core`) directly into `build/cov/<sim>/<block>/<tier>/`: `merged/`, `dut_summary.txt`, `summary.txt`, `functional.txt`, `uncovered.txt`, `assertions.txt`, `html/` and `imc.log` (raw IMC metrics; pass `COV_REFINE=<file>` only if applying a manual `.vRefine`). Inspect with `make cov BLOCK=<block> TIER=<tier>` (`GUI=0` for CLI) or `make cov-report BLOCK=<block> TIER=<tier>`.

## Conventions

- Scripts must work from any directory: resolve paths from `$PROJ_ROOT`, never from the current directory.
- Scripts write output to `build/` only.
- Start every script with a shebang and a short usage comment.
- Use Python for anything with real logic; keep shell scripts to simple glue.
- Keep everything tool-specific in `sim/<tool>/` so other directories stay simulator-agnostic. A new
  simulator is a `sim/<tool>/sim.mk` that defines `sim` with the helpers of `sim/sim.mk`.

---
[← Back to project root](../README.md)
