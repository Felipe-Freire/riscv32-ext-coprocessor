// Boot ROM of soc_top, at the reset vector 0x0000_0000 (rtl/mem/mem_bootrom.sv). The testbench
// has loaded the program into the I-TCM and the D-TCM before it releases reset (sw/README.md#boot):
// the ROM only sets the stack, points mtvec at a handler that reports any trap the program does not
// handle itself, and jumps to the program.
//
// `make bootrom` assembles it and writes rtl/mem/mem_bootrom_rom.svh (scripts/utils/gen_bootrom.py),
// which is committed, so synthesis does not need the RISC-V GCC.
//
// A trap that reaches boot_trap ends the run with FAIL on the GPIO, coded so the testbench names the
// cause: GPIO_OUT = 0x8000_0000 | BOOT_TRAP | interrupt << 15 | mcause[14:0], with BOOT_TRAP =
// 0x0BAD_0000 (rtl/top/README.md#test-protocol). mepc goes to the last word of the D-TCM below
// the stack, for whoever reads it in a waveform or through the backdoor.
#define DTCM_TOP   0x10018000
#define ITCM_BASE  0x10000000
#define GPIO_OUT   0x40003000
#define BOOT_TRAP  0x0BAD0000

  .section .text.init, "ax"
  .globl _boot
_boot:
  li   sp, DTCM_TOP
  la   t0, boot_trap
  csrw mtvec, t0
  li   t0, ITCM_BASE
  jr   t0

  .align 2
boot_trap:
  csrr t0, mcause
  li   t1, 0x7FFF
  and  t2, t0, t1            // mcause[14:0]
  srli t0, t0, 31
  slli t0, t0, 15            // interrupt bit at 15
  or   t2, t2, t0
  li   t1, BOOT_TRAP
  or   t2, t2, t1
  li   t1, 0x80000000
  or   t2, t2, t1
  csrr t0, mepc
  li   t1, DTCM_TOP - 4
  sw   t0, 0(t1)
  li   t1, GPIO_OUT
  sw   t2, 0(t1)
1:
  j    1b
