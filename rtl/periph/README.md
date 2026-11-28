# Peripherals

The register-mapped peripherals of the control bus, each an AXI4-Lite 32-bit slave of the control
crossbar (`soc_pkg::axil_req_t`, `axil_rsp_t`) with a 4 KiB window. The offset is the low 12 bits
of the address. Both answer SLVERR to any other offset and to a write of a read-only register, and
change nothing then. Writes honor `WSTRB`. Like the other register files, each takes one access at
a time per channel: AW and W together, and the next read or write once the response of the
previous one is taken.

| Module | Base | Interrupt | Ports besides `clk_i`, `rst_ni`, `reg_req_i`, `reg_rsp_o` |
|---|---|---|---|
| [`periph_timer`](periph_timer.sv) | `0x4000_0000` | `irq_o` → `irq_timer_i` of the core (`MTIP`) | `irq_o` |
| [`periph_gpio`](periph_gpio.sv) | `0x4000_3000` | — | `gpio_i[31:0]`, `gpio_o[31:0]` |

## Timer

RISC-V machine timer. `mtime` counts `clk_i` cycles, and `irq_o` (`MTIP`) is high while
`mtime ≥ mtimecmp`.

| Offset | Name | Access | Reset | Description |
|---|---|---|---|---|
| `0x00` | `MTIME_LO` | RW | 0 | `mtime[31:0]` |
| `0x04` | `MTIME_HI` | RW | 0 | `mtime[63:32]` |
| `0x08` | `MTIMECMP_LO` | RW | `0xFFFF_FFFF` | `mtimecmp[31:0]` |
| `0x0C` | `MTIMECMP_HI` | RW | `0xFFFF_FFFF` | `mtimecmp[63:32]` |

- A write to one half of `mtime` replaces that half and that cycle's count of it; the other half
  keeps counting.
- `irq_o` is registered: it follows `mtime ≥ mtimecmp` one cycle later, so the 64-bit comparison
  never reaches the interrupt logic of the core combinationally. It is a level: it stays high until
  software writes a larger `mtimecmp` (or a smaller `mtime`).
- Software reads `mtime` as `MTIME_HI`, `MTIME_LO`, `MTIME_HI` again, until both `MTIME_HI`
  agree, and writes `mtimecmp` as `MTIMECMP_LO = 0xFFFF_FFFF`, `MTIMECMP_HI`, `MTIMECMP_LO`, so no
  intermediate value triggers the interrupt ([`sw/common/timer.h`](../../sw/common/timer.h)).

## GPIO

32 outputs and 32 inputs of the SoC.

| Offset | Name | Access | Reset | Description |
|---|---|---|---|---|
| `0x00` | `GPIO_OUT` | RW | 0 | Drives `gpio_o` from the cycle after the write |
| `0x04` | `GPIO_IN` | RO | — | `gpio_i`, through a two-flop synchronizer: two cycles of `clk_i` late |

The test programs end by writing `GPIO_OUT = 0x8000_0000 | code`, 0 for a pass
([`sw/common/crt0.S`](../../sw/common/crt0.S)), so the result of a run is on pins of the SoC, the
same at RTL and at gate level ([`rtl/top`](../top/README.md#test-protocol)).

## Verification

| Testbench | Checks |
|---|---|
| [`tb_periph_timer`](../../verif/unit/periph/tb_periph_timer.sv) | A cycle-exact reference of `mtime`, `mtimecmp` and `irq_o`, updated with the writes the timer takes, checks `irq_o` every cycle and every read: reset values, the 64-bit read across a rollover of the low half, `mtimecmp` written the safe way with no spurious interrupt, the interrupt rising at `mtime ≥ mtimecmp` and falling with a larger `mtimecmp`, partial `WSTRB`, SLVERR outside the registers, then 400 random accesses with response backpressure |
| [`tb_periph_gpio`](../../verif/unit/periph/tb_periph_gpio.sv) | `gpio_o` after reset and after writes with full and partial `WSTRB`, read back; the two cycles of synchronization of `GPIO_IN`; SLVERR for a write of `GPIO_IN` and outside the registers with `gpio_o` unchanged; 300 random accesses against a reference |

---
[← Back to RTL](../README.md)
