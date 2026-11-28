# Setting up a machine

Everything the flows need beyond the Cadence tools installs inside the clone, in `.venv/` and
`lib/`, without root. These are the steps for a new machine (a lab workstation, a laptop); each is
a `make` target that can run again and only redoes what is missing.

## 1. What the machine must have

| Requirement | Used for | Check |
|---|---|---|
| Linux x86-64, ~7 GB free in the clone | `.venv` takes about 6 GB (conda tools 2.8 GB, RISC-V GCC and Spike 3.1 GB) | `df -h .` |
| Cadence Xcelium (`xrun`) on `PATH`, with its license | Every simulation; its `svdpi.h` builds the Spike co-simulation library | `xrun -version` |
| Cadence Genus (`genus`) on `PATH` | Synthesis and STA (`make syn`, `make sta`), and the netlists of the gate-level runs | `genus -version` |
| `git`, with access to GitHub | The repository and its submodules (`vendor/`) | `git --version` |
| `make`, `curl`, `flock`, Python 3.9 or newer | The flows; `curl` downloads the pinned tools, `flock` serializes the program builds of a regression | `python3 --version` |
| `g++` 10 or newer | Spike, and the co-simulation library (C++20) | `g++ --version` |

Nothing else is needed from the system: no apt or dnf packages, no `sudo`.

## 2. Clone

```bash
git clone --recurse-submodules git@github.com:Felipe-Freire/riscv32-ext-coprocessor.git
cd riscv32-ext-coprocessor
```

The submodules (`vendor/`) use SSH. Without an SSH key on GitHub on that machine, have git use
HTTPS instead, then fetch them:

```bash
git config --global url."https://github.com/".insteadOf git@github.com:
git submodule update --init --recursive
```

## 3. Tools

```bash
source scripts/setup.sh   # PROJ_ROOT, and .venv once it exists (every new shell)
make venv                 # .venv: Python packages; .venv/eda: ngspice, KLayout, Boost, dtc, Verilator
make riscv-tools          # .venv/riscv: RISC-V GCC (xPack) and Spike, built on .venv/eda
make freepdk45            # lib/freepdk45: FreePDK45 / NanGate views, for syn, sta and gls
source scripts/setup.sh   # again, to activate the new .venv
```

- `make venv` downloads micromamba at a fixed version and checks its SHA-256, then builds
  `.venv/eda` from [`eda-tools.yml`](../../eda-tools.yml) with pinned versions
  ([`scripts/venv.mk`](../../scripts/venv.mk)).
- `make riscv-tools` runs [`setup.sh --conda`](../../setup.sh): the xPack GCC tarball is checked
  against its SHA-256, and Spike is built from `vendor/riscv-isa-sim` against the Boost and `dtc` of
  `.venv/eda` (a few minutes). Spike finds those libraries through its rpath, so it runs from any
  shell.
- The SRAM macros of OpenRAM are already in git (`syn/tech/openram45/views`): `make openram` is
  only for regenerating them, which takes hours.

The installs hold absolute paths (the rpath of Spike, the conda environment). Do not copy `.venv`
to another machine or move the clone: run steps 3 again in each clone instead.

## 4. Check

```bash
make sim TB=tb_rv32_alu                           # Xcelium
make sim SW=sum                                   # GCC and Spike: the core against Spike
make sim UVM=top TEST=soc_boot_test               # soc_top, Spike in lock-step (builds the library)
make regress JOBS=4                               # the smoke tier of every block
make syn BLOCK=core && make gls TB=tb_rv32_core   # Genus and the FreePDK45 cell models
```

Each `make sim` ends with a `[sim] PASS` or `[sim] FAIL` line; `make regress` with a table. The
simulators write to `build/` only; `make clean` removes it and leaves `.venv` alone.

## Problems

| Message | Cause, fix |
|---|---|
| `Permission denied (publickey)` while cloning a submodule | No SSH key on GitHub: the HTTPS rewrite of step 2 |
| `[sim] ... spike not found, run make riscv-tools` | Step 3 not run, or `RISCV` pointing elsewhere |
| `No Spike library in .venv/riscv/lib` (UVM=top) | The same: `make riscv-tools` |
| `No svdpi.h in ...` | `xrun` not on `PATH`, or installed in an unusual layout: `make ... SVDPI_INC=<xcelium>/tools.lnx86/include` |
| `GLIBCXX_3.4.30 not found` when running `xrun` by hand on the SoC environment | Spike links the Boost and ICU of `.venv/eda`, which need its newer `libstdc++`; `make sim` preloads it (`LD_PRELOAD=.venv/eda/lib/libstdc++.so.6`), do the same by hand |
| `riscv64-unknown-elf-gcc: command not found` | `make riscv-tools`, or set `RISCV` to another install prefix |
| `No Verilog cell models for freepdk45` (gls) | `make freepdk45` |

---
[← Back to documentation](../README.md)
