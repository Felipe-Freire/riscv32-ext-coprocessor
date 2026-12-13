# Systolic array: physical configurations

Synthesis and STA reports of `coproc_top` built with three array sizes. The RTL is the same: only
the `Dim` parameter changes (`PARAMS`, [`syn/README.md`](../../../syn/README.md)), and the C stream
stays at the 128 bits of the SoC (`CDataWidth=128`, so a tile row is 1, 2 or 4 C beats). The A and B
streams are `Dim` × 8 bits wide; the SoC uses `Dim` = 8, whose 64-bit streams match the DMA.

All runs: Genus 25.13, FreePDK45 NanGate `slow` corner (0.95 V, 125 °C) plus the OpenRAM view of the
kit, PLE wires, `EFFORT=medium`, clock gating on, `clk_i` at 10 ns, [`coproc_top.sdc`](../../../syn/constraints/coproc_top.sdc).
Every configuration passes the unit testbench [`tb_coproc_top`](../../../verif/unit/coproc/tb_coproc_top.sv)
(`make sim TB=tb_coproc_top`: 2×2, 4×4, 8×8 and 16×16 arrays, 9 236 checks, 0 errors), and `Dim` = 8
is the one verified in `coproc/uvm`, `coproc/gls` and the SoC.

## The three configurations, array clock at 10 ns

| | `Dim` = 4 (4×4) | `Dim` = 8 (8×8) | `Dim` = 16 (16×16) |
|---|---|---|---|
| PEs, MAC per cycle | 16 | 64 | 256 |
| A, B stream width | 32 b | 64 b | 128 b |
| Cell area (µm²) | 40 641 | 109 938 | 378 310 |
| Cells | 10 944 | 32 538 | 116 773 |
| Flip-flops | 3 079 | 6 316 | 18 169 |
| Clock-gating cells | 52 | 52 | 565 |
| Worst slack, synthesis (`slow`) | +1.939 ns | +1.929 ns | +1.911 ns |
| STA `slow` / `typical` | +1.939 ns / +3.377 ns | +1.929 ns / +3.377 ns | +1.911 ns / +3.377 ns |
| Power, Genus estimate (mW) | 2.56 | 7.45 | 27.36 |
| Critical path | `u_core/state_q_reg[0]/CK` → `acc_q_reg[31]`, 7.39 ns | `u_core/state_q_reg[0]/CK` → `acc_q_reg[31]`, 7.40 ns | `u_core/state_q_reg[0]/CK` → `acc_q_reg[31]`, 7.42 ns |

At 10 ns the worst `slow` path of every configuration starts at the state register of the
sequencer and ends in an accumulator, with about 7.4 ns of data path: Genus stops optimizing once
the constraint is met, so it is not the limit of the array (below). At `typical` the worst path is
the same in the three: the register port's input-to-output path `s_axil_wvalid_i` →
`s_axil_wready_o`, on `clk_i`.

## Area and power against the array clock

The same three arrays synthesized with `ACC_CLK_PERIOD` = 5, 3 and 2 ns (`slow`). Genus trades area
for speed until the slack is about zero, so a met run gives a lower bound of f<sub>max</sub>, and a
violated one its estimate, 1 / (period − slack):

| `clk_acc_i` | 4×4: slack, area (µm²), power (mW) | 8×8: slack, area (µm²), power (mW) | 16×16: slack, area (µm²), power (mW) |
|---|---|---|---|
| 10 ns (100 MHz) | +1.939 ns, 40 641, 2.56 | +1.929 ns, 109 938, 7.45 | +1.911 ns, 378 310, 27.36 |
| 5 ns (200 MHz) | +0.001 ns, 45 066, 4.59 | +0.001 ns, 127 491, 15.16 | +0.000 ns, 446 352, 59.63 |
| 3 ns (333 MHz) | +0.000 ns, 50 286, 8.52 | +0.000 ns, 144 050, 29.78 | +0.000 ns, 528 710, 119.17 |
| 2 ns (500 MHz) | -0.632 ns, 59 676, 16.20 | -0.555 ns, 190 896, 57.21 | — |

All three close 3 ns (333 MHz). At 2 ns neither the 4×4 nor the 8×8 array closes (the 16×16 one,
25 to 40 minutes per run, was not tried): the period they reach is about 2.6 ns, **f<sub>max</sub> ≈
380 MHz** at `slow`, about the same for every `Dim`, because the critical path stays local to one PE. At 3 ns
it runs from the operand register of a PE through the int8 multiply and the int32 accumulate of
its neighbour; at 2 ns it starts at the output valid of the A or B CDC FIFO and goes through the
step enable of the sequencer into the accumulator. A larger array costs area and power, roughly
with its PEs: 4 times the PEs give 2.7 times the area from 4×4 to 8×8 and 3.4 times from 8×8 to
16×16 at 10 ns (power 2.9 and 3.7 times), because the fixed part (registers, CDC FIFOs, sequencer)
weighs less as `Dim` grows. It does not cost speed. The power column
is the Genus estimate with its default switching activity: it compares the configurations, it is not
a measured value.

## Folders

| Folder | `coproc_top` run | Contents |
|---|---|---|
| [`dim4/`](dim4/), [`dim8/`](dim8/), [`dim16/`](dim16/) | `Dim` = 4, 8, 16 at 10 ns | `syn/`: `summary`, `qor`, `area` (per instance), `gates`, `power`, `timing` (10 worst paths), `check_design`, `messages`; `sta-slow/`, `sta-typical/`: the netlist timed at each corner (`summary`, `clocks`, `qor`, `timing`, `violators`) |
| `dim<N>_acc5/`, `dim<N>_acc3/`, `dim<N>_acc2/` | The same with the array clock at 5, 3 and 2 ns | `syn/`: `summary`, `qor`, `area`, `power`, `timing` |

To build them again:

```bash
make syn BLOCK=coproc CORNER=slow PARAMS="Dim=16 CDataWidth=128" SYN_TAG=dim16
make sta BLOCK=coproc CORNER=typical SYN_TAG=dim16
make syn BLOCK=coproc CORNER=slow ACC_CLK_PERIOD=3 PARAMS="Dim=16 CDataWidth=128" SYN_TAG=dim16_acc3
```

The reports land in `build/syn/coproc_top_<SYN_TAG>/reports/` and
`build/sta/coproc_top_<SYN_TAG>/<corner>/reports/`.

---
[← Back to reports](../README.md)
