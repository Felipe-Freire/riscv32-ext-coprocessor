# riscv-arch-test (ACT4)

Target configuration for running the official RISC-V architectural tests
([`vendor/riscv-arch-test`](../../vendor/riscv-arch-test)) on `rv32_core`.

**Status: all 84 pass.** `make arch-test JOBS=8` builds the 84 self-checking ELFs below and runs
them on `tb_rv32_core_cosim`, in about 10 seconds.

| Suite | Tests | What it checks |
|---|---:|---|
| `I` | 39 | every RV32I instruction |
| `Zicsr` | 6 | the CSR instructions |
| `Sm` | 27 | machine-mode CSRs and trap behaviour |
| `Exceptions` | 4 | exception causes and priorities |
| `InterruptsSm` | 8 | machine timer and external interrupts, through the testbench's CLINT and interrupt generator |

| File | Role |
|---|---|
| `test_config.yaml` | the framework's entry point: compiler, reference model, linker script, UDB config |
| `rv32-coproc.yaml` | the UDB configuration: what the core implements, from [`rtl/core/README.md`](../../rtl/core/README.md) |
| `sail.json` | the same configuration for the Sail reference model, which computes the expected signatures |
| `rvmodel_macros.h` | how a test ends (HTIF `tohost`), what replaces `FENCE.I`, which address faults, how interrupts are raised |
| `link.ld` | the memory map of `tb_rv32_core_cosim`: 4 MiB of RAM at `0x8000_0000` |
| `run_cmd.txt` | the DUT run command, [`run_act_elf.sh`](../../scripts/sim/verilator/run_act_elf.sh) |

## Why bother, given the cosim flow

The two check different things. The co-simulation (`make sim SW=`) compares every retired instruction against Spike,
which is the stronger check but only over the programs in [`sw/tests`](../../sw/README.md) and the
random ones. The architectural tests are the *coverage*: generated from a test plan, one testcase
per coverpoint bin, including the corners nobody writes by hand.

Running them through this flow gives both at once. An ACT ELF halts through the same HTIF `tohost`
word our own programs use, so the testbench needs no changes, and `run_act_elf.sh --trace` dumps
the retirement trace, which `cmp_trace.py` can then compare against Spike. The signature the
framework checks becomes a second opinion rather than the only verdict.

## Prerequisites

[`scripts/install_riscv_tools.sh`](../../scripts/install_riscv_tools.sh) (`make riscv-tools`) installs all three (step 5), and needs network access for it. It puts
`mise` and `sail_riscv_sim` in `$RISCV/bin` (default `.venv/riscv/bin`), pinned with checksums;
`mise` then installs the `uv`, Ruby and Bundler versions pinned by the submodule's `.mise.toml`,
plus the framework's Python packages and the `udb` gem. With `$RISCV/bin` on the `PATH`, the
submodule's `make` finds everything through `mise`.

1. **`uv`** — the framework is a `uv` workspace (`make tests`, `make <config>` all go through it).
2. **UDB** (`udb-gen`, Ruby + Bundler) — generates `tests/env/rvtest_config.h` from the UDB
   configuration. Without it the test sources do not even assemble, since every `env/` header is
   driven by that file.
3. **A reference model for signatures** — `sail_riscv_sim` in `test_config.yaml`. Spike alone is
   not enough for the framework, which wants an expected signature per test; without one the ELFs
   are not self-checking ("SIGRUN" in the framework's logs).

## Configuration

`rv32-coproc.yaml` and `sail.json` describe the same core and must stay in agreement with each other
and with [`rtl/core/README.md`](../../rtl/core/README.md). Change all three together.

* **UDB** (`rv32-coproc.yaml`): extensions `I`, `Zicsr`, `Sm` 1.12. Every parameter has a comment
  naming the part of the core spec it comes from. `udb` validates it on every build; a parameter
  that does not apply to the configuration is an error, not a warning.
* **Sail** (`sail.json`): generated from the submodule's `config/spike/spike-rv32-m/sail.json`,
  which documents every field. Changed from it: RV32I + Zicsr only, privileged 1.12, `mtvec`
  direct only, `mtval` never written, misaligned loads and stores trap, no PMP, no
  `mcountinhibit` or HPM counters, no software interrupt, WFI a no-op, RAM cut to 4 MiB. Check it
  with `sail_riscv_sim --config verif/arch-test/sail.json --validate-config`.

## Known limits of this core

What the configuration already accounts for, and what will still fail on the DUT:

| Core behaviour | Effect on the suite |
|---|---|
| No Zifencei: `FENCE.I` raises an illegal instruction | not in the UDB file, so no `Zifencei` suite; `RVMODEL_FENCEI nop` keeps the framework from emitting it |
| `mtval` reads as zero (legal, the spec allows it) | the UDB `REPORT_*_IN_MTVAL` parameters and Sail's `xtval_nonzero` are all off, so the expected value is 0 |
| M-mode only | no S or U in the UDB file, so no suite needs them |
| The framework raises interrupts through Sail's devices (CLINT at `0x0200_0000`, interrupt generator at `0x0C00_0000`) and writes `mtimecmp` at boot | `tb_rv32_core_cosim` models both at those addresses, driving `irq_timer_i` and `irq_external_i` |
| `mstatush` (`0x310`), `mhpmevent3`..`31`, `mhpmcounter3`..`31`(`h`) and `mconfigptr` (`0xF15`) are read-only zero | privileged 1.12 requires them. The boot code writes `mstatush` and the HPM CSRs and the trap handler reads `mstatush`, so a core that traps on them fails **every** test |
| No `M` extension in hardware | not in the UDB file, so no `M` or `Zmmul` suite |

## Running

```bash
make arch-test JOBS=8                        # Verilator (default, fast) -> build/arch-test/summary.md
make arch-test ACT_EXTENSIONS=I JOBS=8       # one suite
make arch-test SIM=xrun COV=1 JOBS=8         # Xcelium + IMC merge -> build/cov/xrun/core/arch/
make regress BLOCK=core TIER=arch JOBS=8     # same via regression runner (SIM=verilator|xrun, COV=1)
make regress BLOCK=core TIER=uvm COV=1 JOBS=8 # UVM + arch-test merged into 1 IMC DB (core/uvm/)
make cov-report BLOCK=core TIER=arch         # view the standalone ACT4 IMC summary
make arch-test-elfs                          # only build
```

With `COV=1` (auto-selects `SIM=xrun` on `make arch-test`), `tb_rv32_core_cosim` is elaborated once with [`verif/uvm/core/core.ccf`](../uvm/core/core.ccf)
and all 84 ELFs run in parallel via `xrun -R` (raw IMC metrics, no `.vRefine`): **97.38% Block** (372/382),
**96.73% Branch** (296/306), **99.27% Expression** (136/137), **89.28% Toggle** (5138/5755), with
`u_csr` (67/67) and `u_alu` (20/20) at **100.00%**. The 8 uncovered pipeline `freeze_i` blocks stay unexercised
because ACT4 runs with zero-wait memory, and close automatically inside `make regress BLOCK=core TIER=uvm COV=1`.

Each test's log is `build/arch-test/<test>.log`. To see where a test goes wrong, rebuild its suite
with the framework's `DEBUG=True` (objdumps, and Sail's trace and trap report under
`build/.../build/`), and run the `.sig.elf` with `run_act_elf.sh --trace`: it is the same program
Sail ran, so the two traces compare directly.

## Building the ELFs by hand

With `$RISCV/bin` on the `PATH` (see [Prerequisites](#prerequisites)). The framework requires
GCC 15 or later; `make riscv-tools` ([`scripts/install_riscv_tools.sh`](../../scripts/install_riscv_tools.sh)) installs one if needed.

```bash
export PROJ_ROOT=$(git rev-parse --show-toplevel)
export PATH="$PROJ_ROOT/.venv/riscv/bin:$PATH"
cd $PROJ_ROOT/vendor/riscv-arch-test

CONFIG_FILES=$PROJ_ROOT/verif/arch-test/test_config.yaml WORKDIR=$PROJ_ROOT/build/arch-test/work make
```

The ELFs land in `build/arch-test/work/rv32-coproc/elfs/`, and the selected tests are listed in
`build/arch-test/work/rv32-coproc/test_list.md`. `EXTENSIONS=I` restricts the build to one suite.

A single ELF, without the framework:

```bash
scripts/sim/verilator/run_act_elf.sh --elf <test>.elf --trace build/arch-test/<test>.trace
python3 scripts/utils/cmp_trace.py build/sw/<test>.spike.log build/arch-test/<test>.trace
```

---
[← Back to verification](../README.md)
