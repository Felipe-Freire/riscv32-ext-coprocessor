/* Memory image for soc_top (PLATFORM=soc in sw/sw.mk): the Harvard map of rtl/top/README.md.
 *
 *   .text                          I-TCM 0x1000_0000. The core fetches only from the Boot ROM and
 *                                  the I-TCM, and cannot load from either, so nothing else goes here
 *   .args, .rodata, .htif, .data,  D-TCM 0x1001_0000, with the stack at its top. .args is the first
 *   .bss, stack                    64 bytes: parameters the testbench writes before reset (soc.h)
 *   .l2                            L2 0x2000_0000, not loaded: buffers the program or the DMA fills
 *
 * The testbench loads each memory from its own image (elf2hex.py --base --size) before it releases
 * reset; the Boot ROM then sets the stack and jumps to _start at the base of the I-TCM.
 */
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY {
  itcm (rx) : ORIGIN = 0x10000000, LENGTH = 32K
  dtcm (rw) : ORIGIN = 0x10010000, LENGTH = 32K
  l2   (rw) : ORIGIN = 0x20000000, LENGTH = 64K
}

SECTIONS {
  .text : {
    *(.text.init)
    *(.text .text.*)
  } > itcm

  /* Written by the testbench, read by the program (SOC_ARGS in soc.h): never in the image. */
  .args (NOLOAD) : {
    __args_start = .;
    . += 64;
  } > dtcm

  .rodata : {
    *(.rodata .rodata.*)
    *(.srodata*)
  } > dtcm

  .htif ALIGN(64) : {
    *(.htif)
  } > dtcm

  .data : {
    *(.data .data.*)
    *(.sdata*)
  } > dtcm

  .bss (NOLOAD) : {
    __bss_start = .;
    *(.bss .bss.*)
    *(.sbss*)
    *(COMMON)
    __bss_end = .;
  } > dtcm

  .l2 (NOLOAD) : {
    *(.l2 .l2.*)
  } > l2

  _stack_top = ORIGIN(dtcm) + LENGTH(dtcm);

  /DISCARD/ : { *(.comment) *(.note*) *(.riscv.attributes) }
}
