# Top-level entry point. Run `make help` for the targets and their variables.

export PROJ_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))

BUILD_DIR ?= $(PROJ_ROOT)/build

# Blocks: RTL file lists in compile order (vendor IP first) and the top module. Synthesis, STA and
# gate-level simulation pick one with BLOCK=<name>; simulation finds it from the testbench.
# SIM_FLIST_<block>: file lists only the testbenches of the block compile, after its RTL (verification
# IP, or the RTL of another block a testbench runs against). Synthesis never reads them.
BLOCKS           := prim core coproc dma bus mem periph top
# Technology primitives (SRAM wrappers), in the version of MEM_TECH (PRIM_FLIST, syn/tech/tech.mk):
# generic for RTL simulation, the OpenRAM macros for synthesis. The lists that hold them are
# expanded late (=), so each flow gets its own.
RTL_FLIST_prim    = $(PRIM_FLIST)
RTL_TOP_prim     := prim_ram_1p
RTL_FLIST_core   := $(PROJ_ROOT)/rtl/core/core.f
RTL_TOP_core     := rv32_core
RTL_FLIST_coproc  = $(PROJ_ROOT)/vendor/common_cells.f $(PRIM_FLIST) $(PROJ_ROOT)/rtl/coproc/coproc.f
RTL_TOP_coproc   := coproc_top
RTL_FLIST_dma    := $(PROJ_ROOT)/rtl/dma/dma.f
RTL_TOP_dma      := dma_top
# tb_dma_coproc runs the DMA against coproc_top.
SIM_FLIST_dma     = $(PROJ_ROOT)/vendor/common_cells.f $(PRIM_FLIST) $(PROJ_ROOT)/rtl/coproc/coproc.f
RTL_FLIST_bus    := $(PROJ_ROOT)/vendor/common_cells.f $(PROJ_ROOT)/vendor/axi.f \
                    $(PROJ_ROOT)/rtl/common/common.f $(PROJ_ROOT)/rtl/bus/bus.f
RTL_TOP_bus      := bus_top
SIM_FLIST_bus    := $(PROJ_ROOT)/vendor/common_verification.f $(PROJ_ROOT)/vendor/axi_sim.f \
                    $(PROJ_ROOT)/verif/assertions/bus.f
# Memories of the SoC (TCMs, L2 banks) on the primitives of MEM_TECH.
RTL_FLIST_mem     = $(PROJ_ROOT)/vendor/common_cells.f $(PROJ_ROOT)/vendor/axi.f \
                    $(PROJ_ROOT)/rtl/common/common.f $(PRIM_FLIST) $(PROJ_ROOT)/rtl/mem/mem.f
RTL_TOP_mem      := mem_tcm
# tb_mem_fetch runs the Boot ROM and the I-TCM behind the fetch demux of rtl/bus, with its assertion.
SIM_FLIST_mem    := $(PROJ_ROOT)/vendor/common_verification.f $(PROJ_ROOT)/vendor/axi_sim.f \
                    $(PROJ_ROOT)/rtl/bus/bus.f $(PROJ_ROOT)/verif/assertions/bus.f
# Peripherals of the control bus: timer and GPIO.
RTL_FLIST_periph  = $(PROJ_ROOT)/vendor/common_cells.f $(PROJ_ROOT)/vendor/axi.f \
                    $(PROJ_ROOT)/rtl/common/common.f $(PRIM_FLIST) $(PROJ_ROOT)/rtl/periph/periph.f
RTL_TOP_periph   := periph_timer
# The SoC: the whole RTL (rtl/rtl.f, which reads PRIM_FLIST). Its testbenches get the verification IP
# of the bus (axi_sim_mem, the OBI assertions) and the fetch assertions.
RTL_FLIST_top    := $(PROJ_ROOT)/rtl/rtl.f
RTL_TOP_top      := soc_top
SIM_FLIST_top    := $(SIM_FLIST_bus)

.DEFAULT_GOAL := help
.PHONY: help clean

include $(PROJ_ROOT)/scripts/venv.mk
include $(PROJ_ROOT)/syn/tech/tech.mk
include $(PROJ_ROOT)/syn/tech/freepdk45/freepdk45.mk
include $(PROJ_ROOT)/syn/tech/openram45/openram45.mk
include $(PROJ_ROOT)/syn/syn.mk
include $(PROJ_ROOT)/syn/sta.mk
include $(PROJ_ROOT)/sw/sw.mk
include $(PROJ_ROOT)/scripts/sim/sim.mk
include $(PROJ_ROOT)/verif/arch-test/arch-test.mk

define HELP_TEXT
Usage: make <target> [VAR=value ...]

Synthesis and timing (Genus), see syn/README.md
  syn             Synthesize BLOCK (or TOP)                  -> build/syn/<top>/
  syn-list        List the blocks and the modules each one can synthesize
  sta             Static timing of the synthesized TOP at CORNER -> build/sta/<top>/<corner>/
  freepdk45       Download the FreePDK45/NanGate views       -> lib/freepdk45/
  openram         SRAM macros with OpenRAM: layout, DRC/LVS, TT timing (~1 h)
                                                             -> lib/openram45/<macro>/
  openram-char    Their ngspice characterization at every corner (hours)
                                                             -> lib/openram45/<macro>/spice/

Simulation (Xcelium, or Verilator with SIM=verilator), see scripts/README.md
  sim             Run a directed testbench (TB=), a UVM test (UVM= TEST=), a program
                  against Spike (SW=) or on the SoC (UVM=top PROG=) -> build/sim/<sim>/<run>/
  gls             Same as sim, on the synthesized netlist of TOP (run syn first)
  sim-list        List the testbenches, the UVM environments, their tests and the programs
  arch-test       Build the riscv-arch-test ELFs and run them on the core (Verilator), see
                  verif/arch-test/README.md               -> build/arch-test/summary.md
  arch-test-elfs  Only build the riscv-arch-test ELFs     -> build/arch-test/work/
  regress         Run a tier of one block (BLOCK=) or of every block, then a PASS/FAIL table
                                                             -> build/regress/<sim>/<block>/<tier>/
  cov             Open a coverage database in Cadence IMC (GUI by default, GUI=0 for CLI)
  cov-report      Print merged (BLOCK= TIER=) or single-run coverage summary and uncovered bins

  venv            Python packages and EDA tools (ngspice, KLayout, Boost, dtc, Verilator) -> .venv/
  riscv-tools     RISC-V GCC (xPack) and Spike, built on the venv, no root -> .venv/riscv/
Software, see sw/README.md
  sw              Build a program (SW=, PLATFORM=)           -> build/sw/[soc/]
  bootrom         Boot ROM words from sw/boot/boot.S         -> rtl/mem/mem_bootrom_rom.svh

  clean           Remove $(BUILD_DIR)

Design and technology (syn, sta, gls)
  BLOCK                 $(BLOCKS) (default: core)
  TOP                   Top module (default: the block's top, see syn-list)
  CLK_PERIOD            clk_i period in ns (default: 10)
  ACC_CLK_PERIOD        clk_acc_i period of coproc_top in ns (default: CLK_PERIOD)
  EFFORT                Synthesis effort: low, medium, high (default: medium)
  CLOCK_GATING          1 inserts clock-gating cells, 0 keeps enable muxes (default: 1)
  TECH                  freepdk45 (FreePDK45 + NanGate cells) or gpdk045 (standby) (default: freepdk45)
  CORNER                freepdk45: typical, slow, fast (default: typical)
                        gpdk045: slow_vdd1v0, slow_vdd1v2, fast_vdd1v0, fast_vdd1v2 (default: slow_vdd1v0)
  VT                    gpdk045 threshold flavour: svt, lvt, hvt (default: svt)
  RC_CORNER             gpdk045 wire estimation rules: rcworst, typical, rcbest (default: rcworst)
  FREEPDK45, GPDK045    Kit directory (default: lib/freepdk45; the GPDK045 search of syn/tech/tech.mk)
  LIBS= LEFS=           Empty: Genus tutorial library, no physical data
  MACROS, OPENRAM45     OpenRAM macros to generate (default: $(OPENRAM45_MACROS)) and their directory
  MEM_TECH              Memory primitives: generic (flip-flop arrays) or openram45 (OpenRAM macros)
                        (default: generic for sim, the technology's for syn, sta and gls: $(MEM_TECH_IMPL))
  In use here: $(strip $(TECH_NAME))

Simulation
  SIM                   Simulator: xrun, verilator (default: xrun; verilator: directed only)
  TB                    Directed testbench verif/unit/<block>/<TB>.sv
  UVM, TEST             UVM environment verif/uvm/<UVM>/ and its test class
  SEED                  Random seed, or random (default: 1)
  TAG                   Optional run-directory / covtest tag (avoids collisions with PLUSARGS)
  VERBOSITY             UVM verbosity (default: UVM_MEDIUM)
  PLUSARGS              Extra plusargs, e.g. PLUSARGS="+JOBS=10 +BIG_K"
  WAVES=1               Record every signal to waves.shm (open with simvision)
  GUI=1                 Run inside SimVision
  COV=1                 Collect code and functional coverage
  COV_FILE              Xcelium coverage config file (.ccf; default: verif/uvm/<block>/<block>.ccf)
  COV_DB, COV_REFINE    IMC database path (default: auto from BLOCK=/TIER= or sim run) and .vRefine
  IMC                   Cadence IMC executable (default: imc)
  XRUN_OPTS             Extra xrun options
  GLS=1                 Gate level, what gls does; with SDF=1, the delays of SDF_FILE
  SDF_FILE              SDF to annotate (default: the one make syn wrote for TOP)
  CELL_MODELS           Verilog models of the cells (default: found in the kit)
  BLOCK, TIER           regress: verif/regress/<BLOCK>/<TIER>.list; no BLOCK: every block
                        (TIER: smoke, nightly, gls, cosim, riscv_dv, uvm; default: smoke)
  LIST, JOBS            Regression lists instead of BLOCK and TIER, and runs at a time (default: 1)
  PROG                  UVM=top: program of sw/tests the test runs (default: the test's own)

Software and co-simulation against Spike
  PLATFORM              sw: cosim (flat RAM at 0x8000_0000, the default) or soc (soc_top)
  SW                    Program sw/tests/<SW>, random<seed> (gen_random_test.py) or
                        rdv-<test>-<seed> (riscv-dv, verif/riscv-dv/testlist.yaml); with sim,
                        runs on TB (default: tb_rv32_core_cosim) and on Spike, traces compared;
                        with UVM=core, runs in the UVM environment in lock-step with Spike
  RANDOM_COUNT          Instructions of a random<seed> program (default: 2000)
  RDV_OPTS              Extra riscv-dv generator plusargs, e.g. RDV_OPTS=+instr_cnt=2000
  RISCV                 GCC and Spike install prefix, see setup.sh (default: .venv/riscv)
  RISCV_PREFIX          GCC prefix (default: riscv64-unknown-elf-)
  COSIM_TIMEOUT         Cycles before the testbench or the UVM test gives up (default: 1000000)
  COSIM_GNT_WAIT        Cycles a data request waits for its grant (default: 0)
  COSIM_RSP_WAIT        Cycles from grant to response (default: 0)
  COSIM_WAIT_SEED       Nonzero: random waits up to those maxima (default: 0)

Architectural tests (riscv-arch-test)
  ACT_EXTENSIONS        Suites to build and run, e.g. I,Zicsr (default: all the core supports)
  ACT_EXCLUDE           Suites to leave out, e.g. InterruptsSm
  ACT_TIMEOUT           Cycles before a test is declared hung (default: 2000000)
  JOBS                  Tests run at a time (default: 1)

Examples
  make syn BLOCK=coproc CLK_PERIOD=5 ACC_CLK_PERIOD=2.5
  make syn BLOCK=core TOP=rv32_alu
  make sta BLOCK=core CORNER=slow
  make syn BLOCK=core TECH=gpdk045
  make sim TB=tb_rv32_core
  make sim TB=tb_mem_tcm MEM_TECH=openram45
  make syn BLOCK=mem TOP=mem_l2_bank
  make sim TB=tb_rv32_alu SIM=verilator
  make sim SW=sort COSIM_GNT_WAIT=3 COSIM_RSP_WAIT=3 COSIM_WAIT_SEED=1
  make sim SW=rdv-riscv_rand_instr_test-7
  make sim UVM=coproc TEST=coproc_matmul_rand_test SEED=random PLUSARGS=+JOBS=10
  make sim UVM=core TEST=core_irq_test SW=crc32 SEED=random COV=1
  make sim UVM=top TEST=soc_matmul_irq_test SEED=random PLUSARGS="+MAX_DIM=88 +JOBS=3"
  make sim UVM=top TEST=soc_program_test PROG=crc32
  make gls TB=tb_rv32_core SDF=1
  make regress JOBS=4
  make regress BLOCK=top TIER=nightly COV=1 JOBS=4
  make cov BLOCK=top TIER=nightly
  make cov-report BLOCK=top TIER=nightly
  make regress BLOCK=core TIER=cosim JOBS=8 SIM=verilator
  make regress BLOCK=core TIER=uvm JOBS=8
  make regress BLOCK=top TIER=gls
endef
export HELP_TEXT

help:
	@echo "$$HELP_TEXT"

clean:
	rm -rf $(BUILD_DIR)
