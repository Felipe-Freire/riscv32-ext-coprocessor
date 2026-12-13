# UVM environment: core

DUT: `rv32_core`, compiled with `` `define RVFI `` so it has its retirement port
([`rv32_rvfi.sv`](../../../rtl/core/rv32_rvfi.sv)). It runs a program from [`sw/`](../../../sw/README.md) or
riscv-dv. Spike executes the same program in lock-step and checks every instruction as it retires.

The UVM environment does not generate instructions; the program supplies them. The sequences
control what happens around the program: how the memories answer, bus errors, and interrupts.

![rv32_core verification environment](../../../docs/figures/verification-envs-rv32_verif_env.svg)

Source: [`verification-envs.drawio`](../../../docs/diagram/verification-envs.drawio), page `rv32_verif_env`.

| Part | Contents |
|---|---|
| Agents | [`ibus_agent`](../agents/ibus_agent/) (instruction port: memory output one cycle after the fetch, injected access faults), [`obi_agent`](../agents/obi_agent/) (data port: OBI responder with random grant and response delays and error responses, plus a monitor), [`irq_agent`](../agents/irq_agent/) (MTIP and MEIP lines), [`rvfi_agent`](../agents/rvfi_agent/) (passive, one item per RVFI record) |
| Memory | [`mem_model`](../agents/mem_model/mem_model.svh): sparse 4 MiB at `0x8000_0000`, shared by both port agents, loaded from the program's `$readmemh` image |
| Reference | Spike through [`verif/models/riscv`](../../models/README.md) (`libspike_cosim.so`, DPI-C) |
| Scoreboard | `env/core_scoreboard.svh` replays each RVFI record on Spike. It checks the PC, instruction word, next PC, register write, data access (address, byte mask, load and store data) and whether the instruction trapped. It feeds Spike the interrupt lines (`rvfi_ext_mip`) and the injected bus errors (`rvfi_ext_*_fault`). The header lists where the core may legitimately differ from Spike and how Spike is told about it |
| Program monitor | `env/core_sw_monitor.svh`: watches stores to `tohost` (end of run, exit code) and to `irq_ack` (an interrupt line is acknowledged) |
| Coverage | `env/core_coverage.svh`: every RV32I/Zicsr instruction, branches taken and not taken, register hazards at distance 1 to 3 by producer and consumer kind, each CSR by access type, each trap cause, each interrupt line and what it interrupted, data accesses by size and offset, grant and response delays, error responses |

The OBI interface asserts that a request stays unchanged until it is granted. The RVFI interface
asserts that a record never carries X.

## Tests

| Test | What it does |
|---|---|
| `core_base_test` | Zero-wait memories and no interrupts. The program must exit with code 0 and every record must match Spike |
| `core_stall_test` | Random grant (0 to 4 cycles) and response (+0 to 4) delays, which exercise the pipeline freeze |
| `core_irq_test` | Random timer and external interrupts, held until acknowledged or dropped early, with memory delays. At least one interrupt must be taken |
| `core_buserr_test` | Access faults injected on 1% of fetches and 3% of data accesses. crt0 retries each one, so the program must still exit with code 0 and at least one fault of each kind must occur |
| `core_rand_test` | `core_irq_test` with delays and interrupt rates drawn from the seed |

The interrupt and bus-error tests rely on the trap handler `trap_default` in
[`crt0.S`](../../../sw/common/crt0.S). It retries access faults and acknowledges interrupts
through `irq_ack`. Interrupts are enabled only when `irq_enable` is set in the image; `core_irq_test`
writes it into both memories before the run. `trap` and `csr` install their own handler, so they run
only under `core_base_test` and `core_stall_test`. riscv-dv programs bring their own startup code
and have no `irq_ack`.

## Run

```bash
make sim UVM=core TEST=core_base_test SW=sort
make sim UVM=core TEST=core_irq_test SW=crc32 SEED=random COV=1
make sim UVM=core TEST=core_stall_test SW=rdv-riscv_rand_instr_test-1
make regress BLOCK=core TIER=unit SIM=verilator JOBS=8  # unit TBs + Spike trace cosim (TAGS=tb|cosim)
make regress BLOCK=core TIER=uvm JOBS=8                 # core_pc + UVM=core + integrated arch-test
make regress BLOCK=core TIER=uvm COV=1 JOBS=8           # single merged IMC DB -> build/cov/xrun/core/uvm/
make regress BLOCK=core TIER=uvm TAGS=rdv JOBS=8        # subset filter (pc|sw|random|rdv|stall|irq|buserr|rand|arch)
make regress BLOCK=core TIER=arch JOBS=8                # standalone riscv-arch-test (84 ELFs)
make regress BLOCK=core TIER=smoke JOBS=8               # fast @smoke sanity
make cov-report BLOCK=core TIER=uvm
```

`SW=` builds the program, and the run gets `+HEX=` and `+SYM=` for its image and symbol table.
[`core.mk`](core.mk) builds `build/models/libspike_cosim.so` on demand and passes it to xrun
with `-sv_lib`. It also preloads the EDA environment's `libstdc++` (`.venv/eda/lib/libstdc++.so.6`,
falling back to the system one), because the one Xcelium ships is older than what Spike needs. The
environment runs on Xcelium only.

Plusargs: `+TIMEOUT=<cycles>` (`COSIM_TIMEOUT=`), `+SPIKE_TRACE=<file>` (Spike's own commit log),
`+UVM_VERBOSITY=UVM_HIGH` (prints every RVFI record).

A mismatch is reported as two `UVM_ERROR`s: the core's record, then Spike's explanation with the
disassembled instruction. For example:

```
core #64 pc 800001a8 insn 0017b793 -> 800001ac x15=00000000
[order 64 pc 0x800001a8 insn 0x17b793 (seqz    a5, a5)] x15 mismatch: DUT 0x0, Spike 0x1
```

The run stops after 10 mismatches.

## Coverage

[`core.ccf`](core.ccf) scores block, branch, expression, FSM and toggle coverage on `rv32_*`
(excluding simulation-only `rv32_rvfi`), enables all functional covergroups and scores protocol
assertions on `obi_if`, `rvfi_if`, `ibus_if` and `irq_if`. Raw IMC metrics (no `.vRefine`):

- **`core/uvm` (`127/127` pass, `COV=1`):** `tb_core.dut` reaches **98.43% Block** (376/382),
  **98.04% Branch** (300/306), **99.27% Expression** (136/137), **86.85% Toggle** (4998/5755), and
  **100.00% Assertion** (7/7: `obi_if_i` 6/6, `rvfi_if_i` 1/1, 0 failures). Functional coverage:
  **79.53% (307/386 bins, avg 96.24%)** — `cg_branch` 20/20, `cg_trap` 7/7, `cg_irq` 10/10,
  `cg_obi` 53/53 (all 100.00%), `cg_instr` 47/48 (only `I_WFI`, treated as NOP and incompatible
  with standalone Spike), `cg_hazard` 79/98 (80.61%), `cg_csr` 91/150 (60.67%; `cp_addr` 20/22,
  missing `mip` and `marchid`).
- **Integrated with `arch-test` (`ARCH_TEST=1` inside `core/uvm.list`, or standalone `TIER=arch`):**
  `make regress BLOCK=core TIER=uvm COV=1` automatically runs all 84 ACT4 ELFs on Xcelium and
  projects `tb_rv32_core_cosim.dut` → `tb_core.dut` via IMC `merge_config`, closing `u_csr`
  (67/67) and `WFI`/`marchid` inside a **single** database (`build/cov/xrun/core/uvm/`):
  **99.48% Block** (380/382), **99.35% Branch** (304/306), **100.00% Expression** (137/137) and
  **90.30% Toggle** (5197/5755). The sole 2 uncovered blocks/branches are defensive `default: ;`
  arms on exhaustive 3-bit `funct3` cases (`rv32_decoder.sv:126,144`).

## Compared with `tb_rv32_core_cosim`

The directed co-simulation ([`verif/README.md`](../../README.md#comparing-the-core-against-spike))
compares the retirement trace with Spike's commit log after the run. It sees PCs, instruction words
and register writes. This environment also checks store data, load data and addresses, next PCs and
trap entries. It also exercises things the directed testbench cannot reach: interrupts, bus errors
on both ports, and random memory latency.

---
[← Back to verification](../../README.md)
