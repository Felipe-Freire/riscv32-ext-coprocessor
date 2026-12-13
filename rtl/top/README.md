# SoC top

[`soc_top`](soc_top.sv) connects the core, its fetch path, the memories, the interconnect, the DMA,
the coprocessor, the timer and the GPIO. Diagrams: [top level](../../docs/figures/soc-top-level.svg)
and the inside of each part: [CPU subsystem](../../docs/figures/soc-architecture-cpu.svg),
[interconnect](../../docs/figures/soc-architecture-interconnect.svg),
[DMA](../../docs/figures/soc-architecture-dma.svg),
[coprocessor](../../docs/figures/soc-architecture-coprocessor.svg),
[memories](../../docs/figures/soc-architecture-memories.svg),
[peripherals, clock and reset](../../docs/figures/soc-architecture-peripherals.svg).

```
rv32_core fetch -> bus_fetch_demux -+-> mem_bootrom (Boot ROM, logic)        0x0000_0000
                                    +-> mem_tcm I-TCM                        0x1000_0000
rv32_core data  -> bus_top -+-> mem_tcm D-TCM                                0x1001_0000
dma_top AXI4    ->          +-> mem_l2_bank x2 (AXI4 data crossbar)          0x2000_0000
                            +-> AXI4-Lite: periph_timer, dma_top, coproc_top, periph_gpio
dma_top A, B streams -> coproc_top -> C stream -> dma_top
```

## Ports

| Port | Dir | Description |
|---|---|---|
| `clk_i` | in | System clock: core, memories, buses, DMA, timer, GPIO, coprocessor registers |
| `rst_ni` | in | Asynchronous reset, active low |
| `clk_acc_i` | in | Systolic array clock, asynchronous to `clk_i` |
| `gpio_i[31:0]` | in | GPIO inputs, asynchronous (two-flop synchronizer) |
| `gpio_o[31:0]` | out | GPIO outputs; bit 31 ends a test run ([test protocol](#test-protocol)) |

## Clocks and resets

| Domain | Clock | Blocks |
|---|---|---|
| System | `clk_i` | Everything but the systolic array |
| Accelerator | `clk_acc_i` | Systolic array, inside `coproc_top` |

`rst_ni` is the only reset. [`prim_rst_sync`](../prim/prim_rst_sync.sv) releases it on `clk_i`
for the system domain, and `coproc_top` releases its own copy on `clk_acc_i`: assertion is
asynchronous in both, release synchronous. The only clock-domain crossings are inside the
coprocessor (its CDC FIFOs).

## Memory map

| Base | Size | Region | Reached by |
|---|---|---|---|
| `0x0000_0000` | 4 KiB | Boot ROM (reset vector) | Core instruction fetch |
| `0x1000_0000` | 32 KiB | I-TCM | Core instruction fetch |
| `0x1001_0000` | 32 KiB | D-TCM | Core loads and stores |
| `0x2000_0000` | 64 KiB | L2 SRAM, two banks of 32 KiB | Core (AXI4), DMA |
| `0x4000_0000` | 4 KiB | [Timer registers](../periph/README.md#timer) | Core (AXI4-Lite) |
| `0x4000_1000` | 4 KiB | [DMA registers](../dma/README.md#registers) | Core (AXI4-Lite) |
| `0x4000_2000` | 4 KiB | [Coprocessor registers](../coproc/README.md#registers) | Core (AXI4-Lite) |
| `0x4000_3000` | 4 KiB | [GPIO registers](../periph/README.md#gpio) | Core (AXI4-Lite) |

A fetch outside the Boot ROM and the I-TCM, or a load or store anywhere outside the D-TCM, the L2
and the registers, ends in an access fault. The core cannot load data from the Boot ROM or the
I-TCM, so read-only data is linked into the D-TCM. The errors come from:

| Access | Error from | Then |
|---|---|---|
| Fetch outside the Boot ROM and the I-TCM | [`bus_fetch_demux`](../bus/bus_fetch_demux.sv) (`instr_err`) | Instruction access fault |
| Core, outside the D-TCM, the L2 and the control window `0x4000_0000`–`0x4FFF_FFFF` | The demux of the core data port | Load or store access fault |
| Core, in the control window outside the four peripherals | The control crossbar (`DECERR`) | Load or store access fault |
| Core, a register the peripheral rejects | The peripheral (`SLVERR`) | Load or store access fault |
| DMA, outside the L2 | The data crossbar (`DECERR`) | The channel stops with `ERR` |

In the RTL the map, the address rules of the decoders and crossbars and the bus types are in
[`soc_pkg`](../common/soc_pkg.sv); `tb_soc_pkg` checks them against this table. Change both
together.

### Memories

| Memory | Module | Size | RAM (`MEM_TECH=openram45`) | Notes |
|---|---|---|---|---|
| Boot ROM | [`mem_bootrom`](../mem/mem_bootrom.sv) | 4 KiB | Logic | Words from [`mem_bootrom_rom.svh`](../mem/mem_bootrom_rom.svh), `make bootrom`; output registered and held |
| I-TCM | [`mem_tcm`](../mem/mem_tcm.sv) `HoldRdata=1` | 32 KiB | 4 macros | Fetch only; loaded through the backdoor |
| D-TCM | `mem_tcm` | 32 KiB | 4 macros | One-cycle OBI |
| L2 | [`mem_l2_bank`](../mem/mem_l2_bank.sv) ×2 | 2 × 32 KiB | 2 × 4 macros | AXI4 slave on `axi_to_mem` |

[`rtl/mem`](../mem/README.md) has their timing and the macros.

### Matrix buffers in L2

The L2 has two 32 KiB banks selected by address bit 15, so the DMA can read A and B while it
writes C. Software places the matrices in these buffers (layout inside each buffer:
[coprocessor](../coproc/README.md#matrix-layout)):

| Base | Size | Bank | Contents |
|---|---|---|---|
| `0x2000_0000` | 16 KiB | 0 | A (M×K, int8) |
| `0x2000_4000` | 16 KiB | 0 | B (K×N, int8) |
| `0x2000_8000` | 32 KiB | 1 | C (M×N, int32) |

## Boot

The testbench loads the program into the I-TCM and its data into the D-TCM (and the L2, if any)
through the backdoor, then releases reset. The core starts at `0x0000_0000` in the Boot ROM
([`sw/boot/boot.S`](../../sw/boot/boot.S)), which sets `sp` to the top of the D-TCM, points
`mtvec` at its own trap handler and jumps to `0x1000_0000`. A trap the program does not handle
reaches that handler, which ends the run with a FAIL code (below).

## Interrupts

There is no interrupt controller: each source drives one core input.

| Core input | `mip` bit | Source |
|---|---|---|
| `irq_timer_i` | `MTIP` (7) | Timer: `mtime ≥ mtimecmp` |
| `irq_external_i` | `MEIP` (11) | DMA: a channel with `IRQ_EN` set has finished or failed |

## Test protocol

A run ends on the pins, so the same test checks the RTL and the netlist:

- the program ends by writing `GPIO_OUT = 0x8000_0000 | code` ([`crt0.S`](../../sw/common/crt0.S),
  `main()`'s return value): bit 31 says it ended, bits 30:0 hold the code, 0 for a pass;
- a trap nobody handles ends it from the Boot ROM handler with
  `0x8000_0000 | 0x0BAD_0000 | interrupt << 15 | mcause[14:0]`, and `mepc` in the last word of the
  D-TCM;
- the testbenches loop `gpio_o` back to `gpio_i` inverted, which `soc_gpio` checks.

Parameters of a run go the other way: the testbench writes them in the first 64 bytes of the D-TCM
before reset (`SOC_ARGS`, [`sw/common/soc.h`](../../sw/common/soc.h)), and the program leaves
results there.

## Interfaces between blocks

| Interface | From → to | Protocol | Data bits |
|---|---|---|---|
| Instruction fetch | Core → Boot ROM, I-TCM (`bus_fetch_demux`) | OBI subset: always granted, data one cycle later, held while the request is low; `instr_err` outside both | 32 |
| Data | Core → D-TCM, data bus, control bus (demux by address) | OBI | 32 |
| Data bus | Core (OBI → AXI4 bridge), DMA → L2 bank 0, L2 bank 1 | AXI4, 2×2 crossbar; IDs of 2 bits at the masters, 3 at the banks | 128 |
| Control bus | Core (OBI → AXI4-Lite bridge) → timer, DMA, coprocessor, GPIO | AXI4-Lite, 1×4 crossbar | 32 |
| A and B streams | DMA → coprocessor | AXI4-Stream (`TVALID`, `TREADY`, `TDATA`) | 64 |
| C stream | Coprocessor → DMA | AXI4-Stream (`TVALID`, `TREADY`, `TDATA`) | 128 |
| Interrupts | Timer, DMA → core | Level, active-high | 1 each |

Port lists: [core](../core/README.md#ports), [DMA](../dma/README.md#ports),
[coprocessor](../coproc/README.md#ports), [timer and GPIO](../periph/README.md),
[interconnect](../bus/README.md#ports-of-bus_top). The demux, the bridges and both crossbars are
`bus_top`, with its latency and timing in [`rtl/bus`](../bus/README.md#timing). The data bus has a
port per L2 bank because the bank boundary (address bit 15) is a crossbar rule: the DMA reads A and
B from bank 0 while it writes C to bank 1.

## Verification

| Testbench | Checks |
|---|---|
| [`verif/uvm/top`](../../verif/uvm/top/README.md) | `soc_top` running the programs of `sw/tests`: passive monitors on every internal port, scoreboards of routing, DMA (`top_dma_scoreboard`), memories and the coprocessor, OBI/GPIO monitors (`top_obi_coverage`, `top_gpio_monitor`), the register model (BUSY-aware), `soc_top_sva`, external pin stimulus (`seq/`), interrupts, and the core in lock-step with Spike; 19 UVM tests covering the [verification plan](../../docs/verif/verification-plan.md) (T27–T44, incl. T37b) |
| `tb_bus_dma_coproc` | [`bus_top`](../bus/README.md), `dma_top` and `coproc_top` connected as in the SoC, without the core and the memories. An OBI driver on the core data port runs the [matrix multiplication sequence](../../sw/README.md#matrix-multiplication) over the control bus and loads C back over the data bus; the L2 banks are `axi_sim_mem` and `clk_acc_i` is asynchronous. Sizes from one tile to full buffers (8×8×2048, 64×128×128) and random ones, each C checked in the bank and as the core loads it; DMA reads outside the L2 (`ERR`, `irq_o`); at elaboration, the widths of `dma_pkg` and `coproc_pkg` against the buses of `soc_pkg` |

`make sim TB=tb_bus_dma_coproc SEED=random PLUSARGS=+RAND=<n>` adds `n` random sizes (2 by
default). `make sim UVM=top TEST=<test> [PROG=<program>]` runs a test of the SoC.

---
[← Back to RTL](../README.md)
