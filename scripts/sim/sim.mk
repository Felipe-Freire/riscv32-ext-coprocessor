# Simulation, included by the top-level Makefile. Usage: scripts/README.md.
#
# One `make sim` for every simulator: SIM picks scripts/sim/<SIM>/sim.mk, which only knows how to
# compile and run. What runs, the co-simulation against Spike, sim-list and regress live here, so
# they behave the same whatever the simulator.
#
# Directed testbench (TB=): verif/unit/<block>/<TB>.sv. The directory names the block, whose RTL
# file lists come from the top-level Makefile, and the last module of the file is the top.
# UVM test (UVM= TEST=): verif/uvm/<env>/<env>.f with the top tb_<env>; the block is the first word
# of the environment name (core_pc -> core). An environment may add a verif/uvm/<env>/<env>.mk:
# SIM_UVM_PREPARE runs before the simulator, SIM_UVM_ENV sets its environment, SIM_UVM_ARGS go to it.
# Program on the SoC (UVM=top PROG=): sw/tests/<PROG> built with PLATFORM=soc, loaded by the test
# (verif/uvm/top/README.md).
# Co-simulation (SW=): a program from sw/tests runs on the testbench (tb_rv32_core_cosim by default)
# and on Spike, and the two retirement traces are compared. With UVM= the program runs in the UVM
# environment instead (UVM=core), whose scoreboard steps Spike in lock-step itself.

SIM       ?= xrun
TB        ?=
UVM       ?=
TEST      ?=
SEED      ?= 1
TAG       ?=
VERBOSITY ?= UVM_MEDIUM
PLUSARGS  ?=
WAVES     ?= 0
GUI       ?= 0
COV       ?= 0
COV_FILE  ?=
COV_DB    ?=
COV_REFINE ?=
IMC       ?= imc
GLS       ?= 0
SDF       ?= 0
TIER      ?= unit
TAGS      ?=
LIST      ?=
JOBS      ?= 1

SIM_TOOLS  = $(notdir $(patsubst %/,%,$(dir $(wildcard $(PROJ_ROOT)/scripts/sim/*/sim.mk))))

# ---- Co-simulation against Spike ----------------------------------------------------------------
#
# Both sides run the same ELF, Spike from the ELF and the testbench from the $readmemh image of it,
# with memory at the same base address. Spike logs every commit (--log-commits), the testbench logs
# every retirement, and check_sim.py compares the two with scripts/utils/cmp_trace.py.

# $(RISCV) comes from scripts/venv.mk: where make riscv-tools installs Spike, next to the dtc it runs.
SPIKE        ?= $(RISCV)/bin/spike
SPIKE_ISA    ?= rv32i_zicsr
# Machine mode only, like the core: Spike would otherwise implement S and U as well and report
# them in misa (0x40140100 instead of 0x40000100).
SPIKE_PRIV   ?= m
SPIKE_LOG     = $(SW_BUILD)/$(SW).spike.log
COSIM_TIMEOUT?= 1000000

# Memory wait states on the data port. Zero is the fast model: granted at once, response the next
# cycle. A nonzero COSIM_WAIT_SEED makes the waits pseudo-random up to those maxima.
COSIM_GNT_WAIT  ?= 0
COSIM_RSP_WAIT  ?= 0
COSIM_WAIT_SEED ?= 0

ifneq ($(strip $(SW)),)
ifneq ($(strip $(UVM)),)
# The UVM environment loads the image and the symbol table itself, and compares against Spike
# while it runs, so there is no Spike log and no trace to compare afterwards.
COSIM_ARGS   = +HEX=$(SW_HEX) +SYM=$(SW_SYM) +TIMEOUT=$(COSIM_TIMEOUT)
else
TB          := $(or $(TB),tb_rv32_core_cosim)
COSIM_WAITS  = $(if $(filter-out 0,$(COSIM_GNT_WAIT) $(COSIM_RSP_WAIT) $(COSIM_WAIT_SEED)),_w$(COSIM_GNT_WAIT)-$(COSIM_RSP_WAIT)-$(COSIM_WAIT_SEED))
# The testbench writes the trace into its run directory; TOHOST is read from the symbol table
# when the recipe runs, after the program is built.
COSIM_ARGS   = +HEX=$(SW_HEX) +TRACE=trace.txt +TIMEOUT=$(COSIM_TIMEOUT) \
               +GNT_WAIT=$(COSIM_GNT_WAIT) +RSP_WAIT=$(COSIM_RSP_WAIT) +WAIT_SEED=$(COSIM_WAIT_SEED) \
               +TOHOST=$$(awk '$$3 == "tohost" { print $$1 }' $(SW_SYM))
COSIM_CHECK  = --cosim $(SPIKE_LOG) trace.txt --start $(RAM_BASE)
endif
endif

# Builds the program and its Spike log. Parallel regression runs of the same program would race on
# build/sw, so the build is a sub-make under a lock per program.
define COSIM_PREPARE
	@mkdir -p $(SW_BUILD)
	@flock $(SW_BUILD)/.$(SW).lock $(MAKE) --no-print-directory SW=$(SW) sw-build $(if $(strip $(UVM)),,cosim-spike)
endef

.PHONY: cosim-spike

cosim-spike: $(SPIKE_LOG)

# Spike exits with the program's own exit code, which crt0 takes from main: a nonzero one means a
# CHECK in the program failed on the reference itself, so the program is wrong, not the core.
$(SPIKE_LOG): $(SW_ELF)
	@[ -x "$(SPIKE)" ] || { echo "[sim] $(SPIKE) not found, run make riscv-tools first" >&2; exit 1; }
	@echo "[sim] Spike: $(SW)"
	@PATH=$(RISCV)/bin:$$PATH $(SPIKE) --isa=$(SPIKE_ISA) --priv=$(SPIKE_PRIV) --log-commits --log=$@ $< || { \
	  code=$$?; rm -f $@; \
	  echo "[sim] FAIL $(SW): check $$code failed on Spike itself, so the program is wrong" >&2; \
	  exit $$code; }

# ---- What runs ----------------------------------------------------------------------------------

SIM_TB_FILE = $(firstword $(wildcard $(PROJ_ROOT)/verif/unit/*/$(TB).sv))
SIM_UVM_DIR = $(PROJ_ROOT)/verif/uvm/$(UVM)

ifneq ($(strip $(UVM)),)
-include $(SIM_UVM_DIR)/$(UVM).mk
endif

# The program of a SoC test: built under a lock per program (parallel runs share build/sw/soc), and
# its images passed to the test.
ifneq ($(strip $(PROG)),)
PROG_ARGS = +PROG=$(BUILD_DIR)/sw/soc/$(PROG) +PROG_NAME=$(PROG)
define PROG_PREPARE
	@mkdir -p $(BUILD_DIR)/sw/soc
	@flock $(BUILD_DIR)/sw/soc/.$(PROG).lock $(MAKE) --no-print-directory SW=$(PROG) PLATFORM=soc sw-build
endef
endif

ifneq ($(strip $(UVM)),)
SIM_BLOCK   = $(firstword $(subst _, ,$(UVM)))
SIM_TOP     = tb_$(UVM)
SIM_NAME    = $(TEST)$(if $(strip $(SW)),_$(SW))$(if $(strip $(PROG)),_$(PROG))$(if $(strip $(TAG)),_$(TAG))_s$(SEED)
else
SIM_BLOCK   = $(notdir $(patsubst %/,%,$(dir $(SIM_TB_FILE))))
SIM_TOP     = $(shell sed -n 's/^\s*module\s\+\(\w\+\).*/\1/p' $(SIM_TB_FILE) | tail -1)
SIM_NAME    = $(if $(strip $(SW)),cosim_$(SW)$(COSIM_WAITS),$(TB)$(if $(strip $(TAG)),_$(TAG))$(if $(filter-out 1,$(SEED)),_s$(SEED)))
endif

# A run with MEM_TECH set gets its own directory, so the same testbench on both memory primitives
# can run side by side in a regression.
SIM_RUN_DIR = $(BUILD_DIR)/sim/$(SIM)/$(SIM_NAME)$(if $(MEM_TECH),_$(MEM_TECH))$(if $(filter 1,$(GLS)),_gls$(if $(filter 1,$(SDF)),_sdf))

# Macros for the RTL and the testbenches. RVFI gives rv32_core its retirement trace port
# (rtl/core/rv32_rvfi.sv), which tb_rv32_core_cosim and the UVM environment of the core read; a
# netlist has no such port.
SIM_DEFINES = $(if $(filter 1,$(GLS)),,RVFI)

# Checks shared by every simulator, run first by its sim recipe.
define SIM_CHECK
	@test -n "$(strip $(TB)$(UVM))" || \
	  { echo "[sim] Choose TB=<testbench>, UVM=<env> TEST=<test> or SW=<program> (see make sim-list)" >&2; exit 1; }
	@test -z "$(TB)" -o -n "$(SIM_TB_FILE)" || \
	  { echo "[sim] No testbench verif/unit/*/$(TB).sv (see make sim-list)" >&2; exit 1; }
	@test -z "$(UVM)" -o -f "$(SIM_UVM_DIR)/$(UVM).f" || \
	  { echo "[sim] No UVM environment verif/uvm/$(UVM)/$(UVM).f (see make sim-list)" >&2; exit 1; }
	@test -z "$(UVM)" -o -n "$(TEST)" || \
	  { echo "[sim] UVM=$(UVM) needs TEST=<test> (see make sim-list)" >&2; exit 1; }
	@test -z "$(SW)" -o "$(UVM)" != "top" || \
	  { echo "[sim] On the SoC use PROG= instead of SW=: make sim UVM=top TEST=$(TEST) PROG=$(SW)" >&2; exit 1; }
	@test -z "$(SW)" -o -z "$(PROG)" || \
	  { echo "[sim] Choose SW= or PROG=, not both" >&2; exit 1; }
	@test -z "$(PROG)" -o -n "$(UVM)" || \
	  { echo "[sim] PROG= runs on the SoC: make sim UVM=top TEST=<test> PROG=$(PROG)" >&2; exit 1; }
	@test -z "$(PROG)" -o -d "$(PROJ_ROOT)/sw/tests/$(PROG)" || \
	  { echo "[sim] No program sw/tests/$(PROG) (see make sim-list)" >&2; exit 1; }
	@test -n "$(RTL_FLIST_$(SIM_BLOCK))" || \
	  { echo "[sim] Block '$(SIM_BLOCK)' of $(TB)$(UVM) is not in the Makefile block table" >&2; exit 1; }
endef

# Runs the simulator command $(1) in the run directory, then decides PASS or FAIL from its log $(2):
# check_sim.py prints the one [sim] line that regress.py reads.
define SIM_RUN
	cd $(SIM_RUN_DIR) && { $(1); \
	  $(PYTHON) $(PROJ_ROOT)/scripts/sim/check_sim.py $(2) $$? $(notdir $(SIM_RUN_DIR)) \
	    $(if $(strip $(UVM)),--uvm) $(COSIM_CHECK); }
endef

# ---- Simulator ----------------------------------------------------------------------------------

ifeq ($(wildcard $(PROJ_ROOT)/scripts/sim/$(SIM)/sim.mk),)
$(error SIM=$(SIM): no scripts/sim/$(SIM)/sim.mk, choose one of: $(SIM_TOOLS))
endif
include $(PROJ_ROOT)/scripts/sim/$(SIM)/sim.mk

# ---- Lists and regressions ----------------------------------------------------------------------

.PHONY: sim-list regress

sim-list:
	@echo "Simulators (SIM=): $(SIM_TOOLS)"
	@echo "Directed testbenches (TB=):"
	@$(foreach d,$(wildcard $(PROJ_ROOT)/verif/unit/*/),echo "  $(notdir $(patsubst %/,%,$(d))):" \
	  $(basename $(notdir $(wildcard $(d)tb_*.sv)));)
	@echo "UVM environments (UVM=) and their tests (TEST=):"
	@$(foreach f,$(wildcard $(PROJ_ROOT)/verif/uvm/*/*.f),echo "  $(notdir $(basename $(f))):" \
	  $(sort $(filter core_base_test,$(basename $(notdir $(wildcard $(dir $(f))tests/*_test.svh)))) \
	         $(filter-out %_base_test,$(basename $(notdir $(wildcard $(dir $(f))tests/*_test.svh)))));)
	@echo "Programs for co-simulation (SW=):" $(filter-out soc_%,$(notdir $(patsubst %/,%,$(wildcard $(PROJ_ROOT)/sw/tests/*/)))) \
	  "random<seed> rdv-<test>-<seed>"
	@echo "Programs on the SoC (UVM=top PROG=): all of the above but random and rdv," \
	  $(filter soc_%,$(notdir $(patsubst %/,%,$(wildcard $(PROJ_ROOT)/sw/tests/*/))))
	@echo "riscv-dv tests (SW=rdv-<test>-<seed>):" \
	  $$(sed -n 's/^- test: *//p' $(PROJ_ROOT)/verif/riscv-dv/testlist.yaml $(PROJ_ROOT)/vendor/riscv-dv/yaml/base_testlist.yaml 2>/dev/null | sort -u)
	@echo "Regression lists (BLOCK= TIER=unit|uvm|gls|arch|smoke [TAGS=...]):"
	@$(foreach d,$(sort $(wildcard $(PROJ_ROOT)/verif/regress/*/)),echo "  $(notdir $(patsubst %/,%,$(d))):" \
	  $(sort $(basename $(notdir $(wildcard $(d)*.list)))) "(+ virtual smoke)";)

# One list per block and tier, verif/regress/<block>/<tier>.list (unit, uvm, gls, and core/arch).
# BLOCK=<block> (or LIST=<files>) is required — regressions always run one block at a time.
# TIER=smoke is virtual: it selects lines tagged @smoke across unit.list and uvm.list (no extra
# smoke.list files to keep in sync). Default TIER=unit works on every block.
# COV=1: passing runs are merged in IMC -> build/cov/<sim>/<block>/<tier>/.
REGRESS_BLOCK = $(if $(filter command line environment override,$(origin BLOCK)),$(BLOCK))
ifeq ($(strip $(LIST)),)
  ifeq ($(TIER),smoke)
    REGRESS_LISTS = $(if $(REGRESS_BLOCK),$(sort $(wildcard \
                      $(PROJ_ROOT)/verif/regress/$(REGRESS_BLOCK)/unit.list \
                      $(PROJ_ROOT)/verif/regress/$(REGRESS_BLOCK)/uvm.list)))
    REGRESS_TAGS  = $(or $(strip $(TAGS)),smoke)
    REGRESS_EXTRA = $(if $(filter verilator,$(SIM)),--skip-uvm)
  else
    REGRESS_LISTS = $(if $(REGRESS_BLOCK),$(sort $(wildcard \
                      $(PROJ_ROOT)/verif/regress/$(REGRESS_BLOCK)/$(TIER).list)))
    REGRESS_TAGS  = $(strip $(TAGS))
    REGRESS_EXTRA =
  endif
  REGRESS_NAME = --name $(REGRESS_BLOCK)/$(TIER) --tier $(TIER)
else
  REGRESS_LISTS = $(LIST)
  REGRESS_TAGS  = $(strip $(TAGS))
  REGRESS_EXTRA =
  REGRESS_NAME  =
endif

regress:
	@test -n "$(strip $(REGRESS_BLOCK)$(LIST))" || \
	  { echo "[regress] Specify BLOCK=<block> ($(BLOCKS)) or LIST=<files> (see make sim-list)" >&2; exit 1; }
	@test -n "$(strip $(REGRESS_LISTS))" || \
	  { echo "[regress] No list verif/regress/$(REGRESS_BLOCK)/$(TIER).list (see make sim-list)" >&2; exit 1; }
	@RISCV="$(RISCV)" BUILD_DIR="$(BUILD_DIR)" ACT_EXTENSIONS="$(ACT_EXTENSIONS)" \
	  ACT_EXCLUDE="$(ACT_EXCLUDE)" ACT_TIMEOUT="$(ACT_TIMEOUT)" \
	  $(PYTHON) $(PROJ_ROOT)/scripts/sim/regress.py --jobs $(JOBS) --sim $(SIM) \
	    --out $(BUILD_DIR)/regress/$(SIM) $(REGRESS_NAME) \
	    $(if $(REGRESS_TAGS),--tags "$(REGRESS_TAGS)") $(REGRESS_EXTRA) \
	    $(if $(filter 1,$(COV)),--cov-out $(BUILD_DIR)/cov/$(SIM)) \
	    $(if $(strip $(COV_REFINE)),--cov-refine "$(COV_REFINE)") $(REGRESS_LISTS)
