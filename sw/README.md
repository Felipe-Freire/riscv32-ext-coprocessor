# Software

RISC-V programs that run on the core during simulation: ISA tests, coprocessor tests and matrix
multiplication kernels. Programs are compiled to memory images (`.hex`) that the testbench
loads. They build for two platforms (`PLATFORM=`):

| Platform | Memory | End of a run | Runs on |
|---|---|---|---|
| `cosim` (default) | Flat RAM at `0x8000_0000` ([`linker.ld`](common/linker.ld)) | HTIF `tohost` | `tb_rv32_core_cosim` (trace) or [`verif/uvm/core`](../verif/uvm/core/README.md) (lock-step vs. Spike) |
| `soc` | I-TCM, D-TCM and L2 of `soc_top` ([`soc.ld`](common/soc.ld)), one image per memory | `tohost`, then `GPIO_OUT = 0x8000_0000 \| code` | [`verif/uvm/top`](../verif/uvm/top/README.md), Spike in lock-step |

## Contents

| Directory | Contents |
|---|---|
| [`common/`](common/) | Startup code (`crt0.S`), linker scripts (`linker.ld`, `soc.ld`), `check.h`, and for the SoC the map (`soc.h`), the registers of the timer, DMA, coprocessor and GPIO (`timer.h`, `dma.h`, `coproc.h`, `gpio.h`), traps in C (`trap.h`) and one matrix multiplication with its reference (`matrix.h`) |
| [`boot/`](boot/) | The Boot ROM of `soc_top` (`boot.S`); `make bootrom` writes `rtl/mem/mem_bootrom_rom.svh` |
| [`tests/`](tests/) | Assembly and C test programs, one subdirectory per test; `soc_*` run on the SoC only |

## Toolchain

Use the RISC-V GNU toolchain (`riscv64-unknown-elf-gcc` handles RV32 with the flags below). Set
`-march` to the extensions the core implements ([core](../rtl/core/README.md#instructions)):

```bash
riscv64-unknown-elf-gcc -march=rv32i_zicsr -mabi=ilp32 -nostdlib -T common/linker.ld ... -lgcc
```

`-lgcc` provides `__mulsi3` and the divide routines, since the core has no `M` extension. The DMA
and the coprocessor are memory-mapped: software programs them with ordinary loads and stores
through `volatile` pointers. Keep register addresses and fields in a header in `common/` so tests
never hard-code them. Addresses and register maps: [memory map](../rtl/top/README.md#memory-map),
[DMA](../rtl/dma/README.md#registers), [coprocessor](../rtl/coproc/README.md#registers),
[timer and GPIO](../rtl/periph/README.md).

## Building a test

```bash
make sw SW=sum                                    # build/sw/sum.{elf,hex,dis,sym,map}
make sim SW=sum                                   # run it on Spike and on the RTL core, compare
make regress BLOCK=core TIER=unit TAGS=cosim JOBS=8 # every test under tests/, as a table
make sw SW=soc_matmul PLATFORM=soc                # build/sw/soc/soc_matmul.{elf,itcm.hex,dtcm.hex,l2.hex,...}
make sim UVM=top TEST=soc_program_test PROG=crc32 # builds it for the SoC and runs it on soc_top
```

`SW` is a directory under `tests/`; every `.c` and `.S` in it is linked together with
`common/crt0.S`, the linker script of the platform and any shared helper in `common/*.c`. With
`PLATFORM=soc`, `SOC_PLATFORM` is defined, and the image is cut per memory:
`<prog>.itcm.hex`, `.dtcm.hex` and `.l2.hex`, each word 0 at the base of its memory. The flow is in
[`sw.mk`](sw.mk), the comparison against Spike in
[verif/README.md](../verif/README.md#comparing-the-core-against-spike).

## Tests

Each test includes [`common/check.h`](common/check.h) and returns the number of the first `CHECK`
that failed, so the exit code says which one broke. Instruction counts are what the core retires.

| Test | What it covers | Instructions |
|---|---|---|
| `sum`, `sub` | ADD, ADDI, SUB, immediate range, unsigned wraparound and borrow | ~105 |
| `mult`, `div` | `__mulsi3`, `__divsi3`, `__modsi3` from libgcc: no M extension | 745, 1191 |
| `logic` | AND, OR, XOR, SLL, SRL, SRA, shift amount in a register and as an immediate | 141 |
| `compare` | SLT, SLTU and the immediate forms at the signed/unsigned boundaries | 106 |
| `branch` | the six conditional branches taken and not taken, loops | 292 |
| `jump` | JAL, JALR, nested calls, calls through a function pointer | 210 |
| `loadstore` | LB/LBU/LH/LHU/LW, SB/SH/SW, byte lanes, sign extension, little endian | 206 |
| `upper` | LUI and AUIPC: 32-bit constants and PC-relative addresses | 115 |
| `hazard` | assembly: the forwarding paths, the load-use stall, x0 never written | 104 |
| `memcpy` | byte and word copy loops, memset, overlapping move, zero length | 4.8k |
| `recursion` | fib, factorial, mutual recursion: stack frames, saved `ra` | 11.6k |
| `crc32` | CRC-32 bit by bit and through a 256-entry table, both agreeing | 22.8k |
| `sort` | insertion sort and bubble sort over the same array, 48 elements | 50k |
| `matmul` | 8x8 integer matrix multiply, the software reference for the coprocessor | 67k |
| `csr` | assembly: CSRRW/S/C and the immediate forms over every implemented CSR (incl. Priv 1.12 read-only-zero CSRs) | 282 |
| `trap` | assembly: all nine exception causes (incl. `mconfigptr` RO write fault), `mepc`, `mcause`, MRET, `mstatus.MIE`/`MPIE` | 294 |
| `fence` | FENCE and its operand forms, decoded as a no-op | 109 |
| `bitops` | popcount, CLZ, CTZ, bit reversal, byte swap, rotation, field insert | 640 |
| `predictor` | branch patterns built to mispredict: the static prediction and the EX redirect | 14.4k |
| `fixedpoint` | Q15 multiply-accumulate with rounding and saturation | 6.1k |

Every one of them also runs on the SoC (`make sim UVM=top TEST=soc_program_test PROG=<test>`).
`trap` and `upper` know the memory map of each platform (`SOC_PLATFORM`). The `soc_*` programs
need the SoC: they program its peripherals, so they have no Spike reference on the flat platform.
Each reads its parameters from `SOC_ARGS` ([`soc.h`](common/soc.h)), written by the UVM test, with
defaults when it runs alone:

| Program | What it does | Test |
|---|---|---|
| `soc_boot` | The state the Boot ROM leaves: `mtvec` on its handler, interrupts off, stack in the D-TCM, `.rodata` and `.data` loaded, `.bss` zero; `mode = 1` ends with an ECALL nobody handles | `soc_boot_test` |
| `soc_matmul` | C = A·B through the DMA and the coprocessor ([sequence](#matrix-multiplication)), by polling or interrupt, `jobs` back to back, A and B from the test or from `seed`, C checked by the core (`SOC_MODE_CHECK`); `result[0]` the cycles of the last job | `soc_matmul_poll_test`, `soc_matmul_irq_test` |
| `soc_watchdog` | A job the DMA cannot finish (one tile row of A and B for `DIM_M` of two or more), caught by the timer, diagnosed, recovered by sending the rest, then a correct job | `soc_watchdog_test` |
| `soc_concurrent` | The core writes and reads both L2 banks, and reads A and B, while a job runs | `soc_concurrent_test` |
| `soc_faults` | Fetch, load and store outside the map, the Boot ROM and the I-TCM from the data port, DECERR, SLVERR: `mcause`, `mepc`, no register written, no target changed | `soc_faults_test` |
| `soc_timer` | `mtime` against `mcycle`, the 64-bit read across a rollover, MTIP, the interrupt, `mtimecmp` moved down without a spurious interrupt | `soc_timer_test` |
| `soc_gpio` | `GPIO_OUT` by word, halfword and byte, `GPIO_IN` in the testbench loopback (`~gpio_o`), SLVERR | `soc_gpio_test` |
| `soc_dma_err` | DMA `DECERR` on Ch0, Ch1 and Ch2 (polled & interrupt), simultaneous Ch0+Ch1 IRQ hold, and clean matmul recovery | `soc_dma_err_test` |
| `soc_dma_3d` | `IRQ_EN` on Ch0/Ch1, 4 KiB burst splitting on all 3 channels, 3D strides/counts, `BUSY` write protection, partial WSTRB (incl. upper CTRL byte), DMA `SLVERR` | `soc_dma_3d_test` |
| `soc_dma_zero_len` | Zero-length/zero-count DMA starts (`LEN=0`, `CNT1=0`, `CNT2=0`) on Ch0/Ch1/Ch2, verifying immediate `DONE` with `BUSY=0` and no bus traffic *(regression test for the fixed `dma_regs.sv:115` bug)* | `soc_dma_zero_len_test` |
| `soc_bus_stress` | 1/2/4-byte R/W on D-TCM, all 4 L2 lanes of both banks, all 4 peripherals, `SLVERR` R/W on all 4 peripherals, and direct `L2 <-> Periph` / `Periph <-> Periph` transitions | `soc_bus_stress_test` |
| `soc_irq_stress` | Unmasked/masked timer & external IRQs, in-flight L2 blocking (`CORE-21`), simultaneous `MEIP + MTIP` priority (`MEI > MTI`), and `MRET` re-entry (`CORE-22`) | `soc_irq_stress_test` |
| `soc_cop_stress` | Back-to-back varied-dimension matmuls (full 3×3 tile grid, `K=1`, short/mid/long `K`, `+BIG_K`→`65535`), symmetric/asymmetric early A/B streams, clamped zero dims, `BUSY` reg writes, Bank 0+1 contention | `soc_cop_stress_test` |
| `soc_reset` | Mid-operation async reset during an active matmul, clean reboot verification, and post-reset interrupt-driven matmul | `soc_reset_test` |
| `soc_gpio_ext` | Active asynchronous external `gpio_i` stimulus patterns verifying the 2-FF input synchronizer | `soc_gpio_ext_test` |
| `soc_l2_bank_stress` | Cross-bank DMA split reads (A∈Bank0, B∈Bank1 & mirror) and same-bank R/W collisions in both L2 banks + core contention | `soc_l2_bank_stress_test` |

Random programs are generated rather than written:

```bash
make sim SW=random7 RANDOM_COUNT=3000    # build/sw/random7/random7.S, seed 7
```

[`gen_random_test.py`](../scripts/utils/gen_random_test.py) emits a straight-line RV32I program
per seed. It needs no expected answer, because the trace comparison against Spike is the answer;
it only has to be deterministic and to terminate.

[riscv-dv](../verif/riscv-dv/README.md) generates far richer ones: branches, loops, calls, memory
streams, CSRs, exceptions and their handler.

```bash
make sim SW=rdv-riscv_rand_instr_test-7                         # test of verif/riscv-dv, seed 7
make sim SW=rdv-riscv_loop_test-3 RDV_OPTS=+instr_cnt=2000      # with extra generator plusargs
make regress BLOCK=core TIER=uvm TAGS=rdv JOBS=8
```

Writing a new one: keep the operands of the operation under test in `volatile` variables, or the
compiler folds the operation away and the test checks nothing. There is no libc, so an initialized
local array or struct can fail to link when gcc lowers it to a `memcpy` call; make it `static`, or
put a helper in `common/`. Keep every access naturally aligned unless the test is about traps,
since the core and Spike both trap on a misaligned load or store.

A test that needs other build settings puts them in `tests/<test>/test.mk` (`ARCH`, `SPIKE_ISA`,
`COSIM_TIMEOUT`, ...), which is included before the defaults. `SW_SRC` builds a program from
somewhere else entirely; the generated random programs live in `build/sw/random<seed>/`.

Two instructions cannot be co-simulated against standalone Spike, both for the same kind of
reason, and both are left out of the tests on purpose:

| Instruction | Core | Spike |
|---|---|---|
| `WFI` | no-op | waits for an interrupt nothing can raise, so the reference never finishes |
| `FENCE.I` | illegal instruction: no Zifencei ([decoder](../rtl/core/units/rv32_decoder.sv)) | executes it as a no-op whatever `--isa` says |

The DPI co-simulation in [`verif/models`](../verif/models/README.md) has a
`wfi_as_nop` option for the first; the second needs the core to accept `FENCE.I` as a no-op, which
would be legal for an in-order core with no instruction cache.

`crt0.S` sets the stack, zeroes `.bss`, calls `main` and ends the run by writing
`(main() << 1) | 1` to the HTIF `tohost` word: Spike exits with that code and the testbench stops
on the same store, so a program needs no testbench-specific exit path. On the SoC it then writes
`GPIO_OUT = 0x8000_0000 | main()`, which ends the run on the pins, at RTL and at gate level
([test protocol](../rtl/top/README.md#test-protocol)).

A program that expects a trap on the SoC installs its own handler in C ([`trap.h`](common/trap.h):
`TRAP_HANDLER`, `trap_install`); any other trap reaches the Boot ROM handler, which ends the run
with `0x8BAD_0000 | interrupt << 15 | mcause`.

## Boot

The testbench loads the I-TCM, the D-TCM and the L2 before it releases reset. The core starts in
the Boot ROM at `0x0000_0000` ([`boot/boot.S`](boot/boot.S)), which sets the stack pointer to the
top of the D-TCM, points `mtvec` at its trap handler and jumps to the program at `0x1000_0000`
(I-TCM). Code goes in the I-TCM; data, read-only data and the stack go in the D-TCM, because the
core cannot load from the Boot ROM or the I-TCM. The first 64 bytes of the D-TCM are `.args`
(`SOC_ARGS`), left for the testbench. `make bootrom` rebuilds the ROM words after a change of
`boot.S`; they are committed, so synthesis needs no GCC.

## Matrix multiplication

`C = A·B` with A, B and C in their [L2 buffers](../rtl/top/README.md#matrix-buffers-in-l2), stored
in the [coprocessor layout](../rtl/coproc/README.md#matrix-layout). With `Ti = M/8` and `Tj = N/8`:

1. Coprocessor: write `DIM_M`, `DIM_N`, `DIM_K`, then `CTRL.START`. It waits for data.
2. DMA, one transfer per channel:

   | Channel | `ADDR` | `LEN` | `CNT1` | `STRIDE1` | `CNT2` | `STRIDE2` |
   |---|---|---|---|---|---|---|
   | 2 (C) | `0x2000_8000` | 4·M·N | 1 | 0 | 1 | 0 |
   | 0 (A) | `0x2000_0000` | 8·K | Tj | 0 | Ti | 8·K |
   | 1 (B) | `0x2000_4000` | K·N | Ti | 0 | 1 | 0 |

   Set `CTRL.IRQ_EN` on channel 2 only, then write `CTRL.START` on channels 2, 0 and 1.
3. Wait until channel 2 reports `DONE` or any channel reports `ERR`: poll `STATUS`, or set
   `mie.MEIE` and `mstatus.MIE` and handle it in the trap handler. `WFI` is a no-op, so the wait is
   always a loop.
4. Write 1 to the `DONE` bits to clear them, then read C from L2.

Channel 0 sends panel `i` of A once for each tile in tile row `i` (stride 0), channel 1 sends all
of B once per tile row, and channel 2 writes the tiles in the order the array produces them. To
measure a run, read `mcycle` before step 1 and after step 3.

## Conventions

- Build products (`.o`, `.elf`, `.hex`, disassembly) go to `build/sw/`, never into this directory.
- Each test reports pass/fail the same way (e.g. writing to a fixed "tohost" address) so the
  testbench can check every program with the same logic.

---
[← Back to project root](../README.md)
