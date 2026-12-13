# Synthesis and timing

ASIC synthesis and static timing analysis with Cadence Genus. `TECH` picks the technology:

| `TECH` | Cells | Kit | Use |
|---|---|---|---|
| `freepdk45` (default) | NanGate Open Cell Library | `lib/freepdk45`, downloaded by `make freepdk45` from [mflowgen/freepdk-45nm](https://github.com/mflowgen/freepdk-45nm) at a fixed commit, with checksums ([`tech/freepdk45/`](tech/freepdk45/)) | Open 45 nm PDK. Its SRAM macros come from OpenRAM, on the same layers, with their views in git ([`tech/openram45/`](tech/openram45/README.md)). It cannot be fabricated: area and timing are estimates |
| `gpdk045` (standby) | gsclib045 | `/apps/cds/installs/STRATUS2501/share/stratus/techlibs/GPDK045`, then `lib/GPDK045` or `lib/` | Cadence generic 45 nm kit, which has no memories; kept for when the lab libraries are checked |

Both estimate the wires from the placement Genus predicts (PLE): from the LEF and the capacitance
table of the kit in FreePDK45, which has no QRC rules, and from the QRC rules in GPDK045.
`FREEPDK45=<dir>` or `GPDK045=<dir>` points at another copy of the kit. Without the kit of the
chosen `TECH`, or with `LIBS=`, the flows use the Genus tutorial library, whose area and timing only
compare RTL versions with each other. `make help` shows the technology in use.

## Running

```bash
source scripts/env.sh
make freepdk45                                  # once: FreePDK45/NanGate views to lib/freepdk45
make openram                                    # only to regenerate the SRAM macros, about an hour (builds .venv)
make openram-char                               # optional, hours: SPICE timing of the macros at every corner
make syn-list                                   # blocks and the modules each one can synthesize
make syn                                        # core: rv32_core
make syn BLOCK=coproc ACC_CLK_PERIOD=5          # coprocessor: coproc_top, array clock at 5 ns
make syn BLOCK=core TOP=rv32_alu CLK_PERIOD=5   # any module of the block's file lists
make sta BLOCK=coproc CORNER=slow               # time the coproc_top netlist at another corner
make syn BLOCK=core TECH=gpdk045                # the same block on the GPDK045 cells
make syn BLOCK=coproc CORNER=slow PARAMS="Dim=16 CDataWidth=128" SYN_TAG=dim16   # 16x16 array
make sta BLOCK=coproc CORNER=typical SYN_TAG=dim16   # time that netlist: same SYN_TAG
```

`make help-syn` lists every synthesis variable. The main ones:

| Variable | Default | Meaning |
|---|---|---|
| `BLOCK` | `core` | `prim`, `core`, `coproc`, `dma`, `bus`, `mem`, `periph` or `top` (`soc_top`): selects the file lists and the default top |
| `TOP` | Block top | Any module of the block's file lists |
| `PARAMS` | | Parameters of `TOP` at elaboration, as `name=value` words (`PARAMS="Dim=4 CDataWidth=128"`). The netlist keeps the module name of `TOP`, and `summary.rpt` lists the values |
| `SYN_TAG` | | Run directory `build/syn/<top>_<SYN_TAG>/` instead of `build/syn/<top>/`, so several configurations of a top (parameters, corner, clock, technology) keep their netlists side by side. `make sta` and `make gls` take the same `SYN_TAG` to read that netlist |
| `CLK_PERIOD`, `ACC_CLK_PERIOD` | `10`, `CLK_PERIOD` | `clk_i` and `clk_acc_i` periods in ns |
| `TECH` | `freepdk45` | `freepdk45` or `gpdk045` |
| `CORNER` | `typical` | Liberty corner. FreePDK45: `typical` (1.1 V, 25 °C, the corner of the analytical timing of the OpenRAM macros), `slow` (0.95 V, 125 °C), `fast` (1.25 V, 0 °C). GPDK045: `slow_vdd1v0` (default there), `slow_vdd1v2`, `fast_vdd1v0`, `fast_vdd1v2` |
| `MEM_TECH` | The technology's | Memory primitives ([`rtl/prim`](../rtl/prim/README.md#memory-technology-mem_tech)): `openram45`, the OpenRAM macros, with FreePDK45; `generic`, flip-flop arrays, with GPDK045 or the tutorial library. With `openram45` the macro Liberty and LEF files join those of the cells |
| `VT`, `RC_CORNER` | `svt`, `rcworst` | GPDK045 only: threshold flavour and wire estimation rules |
| `LIBS`, `LEFS` | The kit's | Liberty and LEF files; empty selects the tutorial library |
| `CLOCK_GATING` | `1` | Clock-gating cells where the library has them |
| `EFFORT` | `medium` | `low`, `medium` or `high` |

`make syn` writes to `build/syn/<top>/` (`build/syn/<top>_<SYN_TAG>/` with `SYN_TAG`): `genus.log`, `reports/` (`summary.rpt` with slack, area
and cell counts, then area per instance, timing, gates, power, `check_design`) and `outputs/`
(netlist, SDC and SDF). `make sta` reads that netlist and SDC and writes to
`build/sta/<top>/<corner>/`: `reports/` (`summary.rpt`, worst paths, endpoints, design-rule
violations) and `outputs/<top>.sdf` (`build/sta/<top>_<SYN_TAG>/<corner>/` with `SYN_TAG`). Genus has no hold analysis, so STA checks setup and design
rules only; hold waits for Tempus.

## Results

The tops of the blocks at 10 ns (`coproc_top` with `clk_acc_i` at 10 ns too), `EFFORT=medium`,
clock gating on, [`default.sdc`](constraints/default.sdc) and the PLE wires of each kit. Area in
µm² from the Liberty files. The first columns are the sign-off netlists, synthesized at FreePDK45
`slow` (0.95 V, 125 °C), on which the gate-level regressions run; STA times each of them at `slow`
and at `typical` (1.1 V, 25 °C). The last columns are the same tops synthesized at FreePDK45
`typical` (`SYN_TAG=typical`) and at GPDK045 `slow_vdd1v0` (0.9 V, 125 °C, `SYN_TAG=gpdk045`),
which has no memories:

| Top | Slack | Area | Cells | Flip-flops | Clock gates | STA `slow`, `typical` | Synthesized at `typical`: slack, area | GPDK045: slack, area |
|---|---|---|---|---|---|---|---|---|
| `rv32_core` | +0.730 ns | 21 526 | 5 711 | 1 639 | 45 | +0.730 ns, +2.695 ns | +2.860 ns, 21 046 | +0.008 ns, 26 960 |
| `coproc_top` | +1.929 ns | 109 938 | 32 538 | 6 316 | 52 | +1.929 ns, +3.377 ns | +3.381 ns, 97 839 | +1.144 ns, 130 439 |
| `dma_top` | +0.851 ns | 68 732 | 15 654 | 7 545 | 149 | +0.851 ns, +3.385 ns | +3.385 ns, 68 309 | +0.003 ns, 87 426 |
| `bus_top` | +0.627 ns | 17 135 | 4 700 | 1 174 | 64 | +0.627 ns, +2.719 ns | +2.574 ns, 17 173 | +0.096 ns, 19 904 |
| `mem_tcm` | +0.646 ns | 374 376 | 281 | 4 | 0 | +0.646 ns, +0.990 ns | +0.990 ns, 374 376 | — |
| `mem_l2_bank` | +0.004 ns | 379 258 | 1 496 | 424 | 15 | +0.004 ns, +1.024 ns | +1.024 ns, 379 176 | — |
| `soc_top` | +0.001 ns | 1 722 973 | 62 600 | 17 437 | 352 | +0.002 ns, +2.852 ns | +1.337 ns, 1 708 771 | — |

The two memories (`BLOCK=mem`, [`rtl/mem`](../rtl/mem/README.md#synthesis)) are on the OpenRAM
macros, 4 each (373 596 µm²); `soc_top` instantiates 16 macros (1 494 384 µm² of its 1 722 973 µm²
total cell area, 0 latches). Its worst path is half a cycle: an I-TCM macro reads on the falling
edge of the clock (`clk0` → `dout0`), and the instruction goes through the row mux of the TCM, the
fetch demux and the branch prediction of ID to the PC register of the core (4.34 ns of the 5 ns). The macros keep their analytical TT timing at
`slow` too, and GPDK045 has no memories to compare with. `make sta` gives the slack of the synthesis
at the same corner (`soc_top`: +0.002 ns against +0.001 ns). `check_design` has no unresolved
references, undriven or multidriven ports, and every cell has its LEF. The reports of these runs are
in [`docs/reports`](../docs/reports/README.md#sign-off-netlists).

The gate-level regression ([`core/gls.list`](../verif/regress/core/gls.list) 2/2,
[`coproc/gls.list`](../verif/regress/coproc/gls.list) 4/4, [`dma/gls.list`](../verif/regress/dma/gls.list)
7/7, [`top/gls.list`](../verif/regress/top/gls.list) 15/15) runs on the `slow` netlists, with and
without SDF, with 0 timing violations: no hold is fixed before place and route, so at `typical` the
flops that drive other flops directly (synchronizers, reset release) break the hold time of the next one.

### Systolic array configurations

`coproc_top` with a 4×4, an 8×8 (the SoC) and a 16×16 array, `PARAMS="Dim=<n> CDataWidth=128"`,
at `slow`; [`docs/reports/coproc-array`](../docs/reports/coproc-array/README.md) has their reports,
STA at both corners and the same arrays with the array clock at 5, 3 and 2 ns:

| Array | PEs | Area | Cells | Flip-flops | Slack at 10 ns | STA `slow` / `typical` | Power (mW, est.) | f<sub>max</sub> of the array (`slow`) |
|---|---|---|---|---|---|---|---|---|
| 4×4 | 16 | 40 641 | 10 944 | 3 079 | +1.939 ns | +1.939 ns / +3.377 ns | 2.56 | ≈ 380 MHz |
| 8×8 (SoC) | 64 | 109 938 | 32 538 | 6 316 | +1.929 ns | +1.929 ns / +3.377 ns | 7.45 | ≈ 391 MHz |
| 16×16 | 256 | 378 310 | 116 773 | 18 169 | +1.911 ns | +1.911 ns / +3.377 ns | 27.36 | ≥ 333 MHz |

### SRAM macro

The SRAM macro, from [OpenRAM](tech/openram45/README.md): layout with supply rings and pins on the
edge, DRC clean and LVS match with KLayout. Its timing from `make openram` is **an analytical
estimate**, and an optimistic one (one ngspice simulation at TT gives 0.670 ns for the 0.362 ns
below). OpenRAM's model gives a negative delay at SS and the same setup and hold at every corner,
so `make openram` writes only the TT Liberty file, which every `CORNER` reads until
`make openram-char` adds the SPICE ones.

| Macro | Area | `clk0` → `dout0` (TT, analytical) | Setup / hold (TT, analytical) |
|---|---|---|---|
| `sram_sp_2048x32_m8`, 2048 × 32 | 93 399 (238.6 × 391.5 µm) | Half a period + 0.36 ns: the falling edge, then 0.362 ns | 0.009 / 0.001 ns |

## Contents

| Path | Contents |
|---|---|
| [`tech/tech.mk`](tech/tech.mk) | Technology: `TECH` selection, kit paths, corners, cell models; tutorial library fallback |
| [`tech/freepdk45/`](tech/freepdk45/) | `make freepdk45`: download of the FreePDK45/NanGate views, the commit they come from and their checksums |
| [`tech/openram45/`](tech/openram45/README.md) | `make openram`, `make openram-char`: OpenRAM configurations of the SRAM macros, their flow, ports, size and timing |
| [`tech/tutorial_cells.v`](tech/tutorial_cells.v) | Simulation models of the tutorial library, for gate-level simulation without the kit |
| [`syn.mk`](syn.mk), [`genus/syn.tcl`](genus/syn.tcl) | `make syn`: read, elaborate, `syn_generic`, `syn_map`, `syn_opt`, reports |
| [`sta.mk`](sta.mk), [`genus/sta.tcl`](genus/sta.tcl) | `make sta`: timing of the netlist at one corner, SDF |
| [`genus/sdf.tcl`](genus/sdf.tcl) | SDF with an ideal clock (clock-gating cells at zero delay), as the timing assumes before CTS |
| [`constraints/`](constraints/) | `default.sdc` for any top (clock on `clk_i`, I/O at 30% of the period, resets untimed); `<top>.sdc` replaces it, as `coproc_top.sdc` does to add `clk_acc_i` |

## Conventions

- The blocks are in [`rtl/blocks.mk`](../rtl/blocks.mk) (included by the top-level [`Makefile`](../Makefile)): file lists in compile order (vendor
  IP first) and default top. To add one, add it to `BLOCKS` with its `RTL_FLIST_<block>` and
  `RTL_TOP_<block>`. The SoC top will read [`rtl/rtl.f`](../rtl/rtl.f), with the technology
  primitive list in place of `rtl/prim/prim.f`.
- Genus reads the file lists with the defines Bender passes to a Genus synthesis (`SYNTHESIS`,
  `TARGET_SYNTHESIS`, `TARGET_GENUS`): the vendor IP leaves out its assertions and the interface
  wrappers Genus cannot parse under them, and RTL puts simulation-only code in `` `ifndef SYNTHESIS``.
  Genus keeps the include directories of a file list to that list, so a list repeats the
  `+incdir+` of every header its files include (`vendor/axi.f` repeats the `common_cells` one).
- A packed struct port (the bus types of `soc_pkg`) is one vector port in the netlist
  (`hdl_flatten_complex_port`), not one port per field, so `make gls` plugs the netlist into the
  testbench of the RTL: `make gls TB=tb_bus_axi_xbar TOP=bus_axi_xbar`.
- PDK files are never committed: a local copy goes in `lib/`, which git ignores (`make freepdk45`
  writes `lib/freepdk45`). The views of the OpenRAM macros that the flows read (Liberty, LEF,
  Verilog model, about 30 KB per macro) are the exception, in
  [`tech/openram45/views/`](tech/openram45/README.md): regenerating a macro takes an hour and
  characterizing it hours, so it is done once and committed. Its GDS and netlists stay in
  `lib/openram45`.
- `make syn` writes the cell set of the netlist to `outputs/cells`; `sta` and `gls` stop when the
  technology in use has other cells, so run `make syn` again after changing `TECH`, `VT` or `LIBS`.
- Netlists, reports and logs go to `build/`, never into this directory.
- Use the same tool version and options for every configuration you compare, so differences in
  area and timing come from the RTL.

---
[← Back to project root](../README.md)
