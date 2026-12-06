// Startup for the bare-metal test programs: stack, .bss, trap handler, main, exit.
//
// Exit goes through HTIF, the protocol Spike already understands: tohost = (code << 1) | 1 stops
// Spike with that exit code, and the testbench stops on the same store. main's return value is the
// code, so 0 means pass.
//
// On PLATFORM=cosim (no SOC_PLATFORM), trap_default is the trap handler unless the program
// installs its own (trap, csr):
//   * an access fault (mcause 1, 5, 7) is retried: the UVM test core_buserr_test injects bus errors,
//     and a faulting access changed nothing, so running the instruction again is safe;
//   * an interrupt is acknowledged through irq_ack (bit 0 timer, bit 1 external), which the UVM
//     environment watches to drop the line, and counted in irq_count;
//   * any other trap is a bug in the program or the core: exit with code 0x100 + mcause.
// It preserves every register: t0 goes through mscratch, t1 through the stack.
//
// On PLATFORM=soc (SOC_PLATFORM), the Boot ROM (sw/boot/boot.S) already pointed mtvec at
// boot_trap, which reports unexpected traps on the GPIO, so crt0 leaves mtvec and interrupts alone.
//
// Interrupts stay disabled unless irq_enable is nonzero. It is 0 in the image; the UVM test
// core_irq_test sets it in both the core's memory and Spike's before the run.
  .section .text.init, "ax"
  .globl _start
_start:
#ifndef SOC_PLATFORM
  // The handler first, so that even a fault injected into the startup code below is handled.
  la   t0, trap_default
  csrw mtvec, t0
#endif

  // Every register to zero, as Spike starts them. The register file has no reset, so on a 4-state
  // simulator a callee-saved register that main saves and restores would otherwise be X on the
  // core and 0 on Spike (Verilator, which is 2-state, hides it).
  .irp r, 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
  li   x\r, 0
  .endr

  la   sp, _stack_top

  // .bss = 0
  la   t0, __bss_start
  la   t1, __bss_end
1:
  bgeu t0, t1, 2f
  sw   zero, 0(t0)
  addi t0, t0, 4
  j    1b
2:
#ifndef SOC_PLATFORM
  // mie.MTIE | mie.MEIE, then mstatus.MIE, only when the testbench asked for interrupts
  la   t0, irq_enable
  lw   t0, 0(t0)
  beqz t0, 3f
  li   t0, (1 << 7) | (1 << 11)
  csrs mie, t0
  csrsi mstatus, 8
3:
#endif
  li   t0, 0
  call main

  // tohost = (code << 1) | 1, code in a0
  .globl exit
exit:
#ifdef SOC_PLATFORM
  mv   s0, a0
#endif
  slli a0, a0, 1
  ori  a0, a0, 1
  la   t0, tohost
  sw   a0, 0(t0)

#ifdef SOC_PLATFORM
  // On soc_top the result also goes to the pins: GPIO_OUT = 0x8000_0000 | code, 0 for a pass
  // (rtl/periph/README.md#gpio). The testbench watches gpio_o, at RTL and at gate level.
  li   t0, 0x40003000
  li   t1, 0x80000000
  or   t1, t1, s0
  sw   t1, 0(t0)
#endif
4:
  j    4b          // Spike polls tohost every few hundred instructions

#ifndef SOC_PLATFORM
  .align 2
  .globl trap_default
trap_default:
  csrw mscratch, t0
  csrr t0, mcause
  bltz t0, 6f              // interrupt
  addi t0, t0, -1          // instruction access fault
  beqz t0, 5f
  addi t0, t0, -4          // load access fault
  beqz t0, 5f
  addi t0, t0, -2          // store access fault
  beqz t0, 5f
  csrr a0, mcause          // anything else: exit with 0x100 + mcause
  ori  a0, a0, 0x100
  j    exit
5:
  csrr t0, mscratch        // retry
  mret
6:
  addi sp, sp, -16
  sw   t1, 0(sp)
  andi t0, t0, 0xf
  li   t1, 1               // timer (cause 7): bit 0
  addi t0, t0, -7
  beqz t0, 7f
  li   t1, 2               // external (cause 11): bit 1
7:
  la   t0, irq_ack
  sw   t1, 0(t0)
  la   t0, irq_count
  lw   t1, 0(t0)
  addi t1, t1, 1
  sw   t1, 0(t0)
  lw   t1, 0(sp)
  addi sp, sp, 16
  csrr t0, mscratch
  mret
  .globl trap_default_end
trap_default_end:
#endif

  .section .htif, "aw", @progbits
  .align 6
  .globl tohost
tohost:
  .dword 0
  .globl fromhost
fromhost:
  .dword 0

#ifndef SOC_PLATFORM
  // Words shared with the UVM environment of the core (verif/uvm/core), outside .bss so the image
  // holds them and a test can patch them before the run.
  .globl irq_enable
irq_enable:
  .word 0
  .globl irq_ack
irq_ack:
  .word 0
  .globl irq_count
irq_count:
  .word 0
#endif
