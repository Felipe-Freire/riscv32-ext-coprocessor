# Reports

Synthesis and timing reports the documentation quotes, copied from `build/` (which git ignores) so
they stay with the code they describe. They are outputs: to change them, run the flow again
([`syn/README.md`](../../syn/README.md)) and copy the new reports here.

| Folder | Contents |
|---|---|
| [`coproc-array/`](coproc-array/README.md) | **Three physical configurations of the systolic array**: `coproc_top` with a 4×4, an 8×8 and a 16×16 array, at 10 ns and with the array clock at 5, 3 and 2 ns |
| [`syn/`](syn/) | The sign-off netlists below: one folder per top with `syn/` (`summary`, `qor`, `area`, `gates`, `power`, `timing`, `check_design`, `messages`) and `sta-slow/`, `sta-typical/` (the same netlist timed at each corner: `summary`, `clocks`, `qor`, `violators`) |

## Sign-off netlists

Every block top and `soc_top` synthesized at FreePDK45 `slow` (0.95 V, 125 °C), 10 ns, the
netlists the gate-level regressions run on (`make syn BLOCK=<block> CORNER=slow`). Area in µm²,
from the Liberty files; the memories and `soc_top` include their OpenRAM macros (4 per memory, 16
in `soc_top`, 93 399 µm² each). STA is `make sta` on that netlist at each corner; the last two
columns are the same tops synthesized again at `typical` and on GPDK045 (`slow_vdd1v0`), which has
no memories:

| Top | Slack | Area | Cells | Flip-flops | Clock gates | STA `slow`, `typical` | Synthesized at `typical`: slack, area | GPDK045: slack, area |
|---|---|---|---|---|---|---|---|---|
| `rv32_core` | +0.730 ns | 21 526 | 5 711 | 1 639 | 45 | +0.730 ns, +2.695 ns | +2.860 ns, 21 046 | +0.008 ns, 26 960 |
| `coproc_top` | +1.929 ns | 109 938 | 32 538 | 6 316 | 52 | +1.929 ns, +3.377 ns | +3.381 ns, 97 839 | +1.144 ns, 130 439 |
| `dma_top` | +0.851 ns | 68 732 | 15 654 | 7 545 | 149 | +0.851 ns, +3.385 ns | +3.385 ns, 68 309 | +0.003 ns, 87 426 |
| `bus_top` | +0.627 ns | 17 135 | 4 700 | 1 174 | 64 | +0.627 ns, +2.719 ns | +2.574 ns, 17 173 | +0.096 ns, 19 904 |
| `mem_tcm` | +0.646 ns | 374 376 | 281 | 4 | 0 | +0.646 ns, +0.990 ns | +0.990 ns, 374 376 | — |
| `mem_l2_bank` | +0.004 ns | 379 258 | 1 496 | 424 | 15 | +0.004 ns, +1.024 ns | +1.024 ns, 379 176 | — |
| `soc_top` | +0.001 ns | 1 722 973 | 62 600 | 17 437 | 352 | +0.002 ns, +2.852 ns | +1.337 ns, 1 708 771 | — |

Gate level on these netlists, without and with SDF (`make regress BLOCK=<block> TIER=gls`): `core`
2/2, `coproc` 4/4, `dma` 7/7, `top` 15/15, with 0 timing violations.

| Folder | Top |
|---|---|
| [`syn/rv32_core/`](syn/rv32_core/) | Core |
| [`syn/coproc_top/`](syn/coproc_top/) | Coprocessor, 8×8 |
| [`syn/dma_top/`](syn/dma_top/) | DMA |
| [`syn/bus_top/`](syn/bus_top/) | Interconnect |
| [`syn/mem_tcm/`](syn/mem_tcm/), [`syn/mem_l2_bank/`](syn/mem_l2_bank/) | Memories |
| [`syn/soc_top/`](syn/soc_top/) | SoC (of its 1.3 MB `check_design.rpt` only the summary: no unresolved reference, no undriven or multidriven port or leaf pin, every cell with its LEF) |

---
[← Back to documentation](../README.md)
