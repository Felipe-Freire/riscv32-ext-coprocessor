# Cadence Xcelium (xrun), the default simulator: included by scripts/sim/sim.mk when SIM=xrun.
# Everything but compiling and running (what runs, co-simulation, sim-list, regress) is in
# scripts/sim/sim.mk.
#
# Gate level (GLS=1): the RTL is replaced by the netlist `make syn` wrote for TOP (default: the
# block's top), the packages and interfaces of the block and the cell models; SDF=1 adds the delays
# of SDF_FILE.
# Testbench-only file lists (SIM_FLIST_<block> in the top-level Makefile: verification IP, or the RTL
# of another block a testbench runs against) are compiled after the design and before the testbench,
# at RTL and at gate level. Synthesis never reads them.

XRUN      ?= xrun
XRUN_OPTS ?=

# Gate level: TOP given on the command line, or the block's top.
GLS_TOP     = $(if $(filter command line environment override,$(origin TOP)),$(TOP),$(RTL_TOP_$(SIM_BLOCK)))
GLS_NETLIST = $(BUILD_DIR)/syn/$(GLS_TOP)/outputs/$(GLS_TOP).v
SDF_FILE   ?= $(BUILD_DIR)/syn/$(GLS_TOP)/outputs/$(GLS_TOP).sdf
SDF_SCOPE  ?= $(SIM_TOP).dut

# ---- xrun command line --------------------------------------------------------------------------

ifeq ($(GLS),1)
# Packages, interfaces and include directories of the block (the testbenches use them), the
# netlist, and the models of the cells and of the memory macros as libraries: zero delay, or the
# SDF delays with timing checks.
SIM_DESIGN = -f gls_pkgs.f $(GLS_NETLIST) \
             $(foreach m,$(TECH_MODELS) $(MEM_TECH_MODELS),-v $(abspath $(m))) -define GLS \
             $(foreach d,$(if $(TECH_TUTORIAL),,$(CELL_MODEL_DEFINES)),-define $(d)) \
             $(if $(filter 1,$(SDF)),-sdf_cmd_file sdf.cmd -neg_tchk,-nospecify -notimingchecks)
else
# The RTL, with the primitives of MEM_TECH, and the models of its macros as a library.
SIM_DESIGN = $(foreach f,$(RTL_FLIST_$(SIM_BLOCK)),-f $(f)) $(foreach m,$(MEM_TECH_MODELS),-v $(m))
endif

SIM_FLISTS = $(foreach f,$(SIM_FLIST_$(SIM_BLOCK)),-f $(f))
XRUN_TB    = $(if $(strip $(UVM)),-f $(SIM_UVM_DIR)/$(UVM).f,$(SIM_TB_FILE))
XRUN_CCF   = $(or $(strip $(COV_FILE)),$(if $(strip $(UVM)),$(wildcard $(SIM_UVM_DIR)/$(UVM).ccf)),$(wildcard $(PROJ_ROOT)/verif/uvm/$(SIM_BLOCK)/$(SIM_BLOCK).ccf))

SIM_ARGS = -64bit -sv -timescale 1ns/1ps -licqueue -l xrun.log -svseed $(SEED) \
           $(SIM_DESIGN) $(SIM_FLISTS) $(XRUN_TB) -top $(SIM_TOP) \
           $(if $(strip $(UVM)),-uvm -uvmhome CDNS-1.2 +UVM_TESTNAME=$(TEST) +UVM_VERBOSITY=$(VERBOSITY)) \
           $(if $(filter 1,$(WAVES)),-access +r -input $(PROJ_ROOT)/scripts/sim/xrun/waves.tcl) \
           $(if $(filter 1,$(GUI)),-gui -access +rwc) \
           $(if $(filter 1,$(COV)),-coverage all -covoverwrite -covtest $(SIM_NAME) $(if $(XRUN_CCF),-covfile $(XRUN_CCF))) \
           $(if $(strip $(UVM)),$(SIM_UVM_ARGS)) $(COSIM_ARGS) $(PROG_ARGS) $(PLUSARGS) $(XRUN_OPTS)

# ---- Targets ------------------------------------------------------------------------------------

.PHONY: sim gls cov cov-report

# The memory primitives (syn/tech/tech.mk): generic at RTL unless MEM_TECH says otherwise, those of
# the synthesis at gate level, so the netlist finds the models of its macros.
sim: MEM_TECH_FLOW = $(if $(filter 1,$(GLS)),$(MEM_TECH_IMPL),generic)

sim:
	$(SIM_CHECK)
	$(MEM_CHECK)
ifeq ($(GLS),1)
	@test -r "$(GLS_NETLIST)" || { echo "[sim] No netlist $(GLS_NETLIST):" \
	  "run make syn BLOCK=$(SIM_BLOCK) TOP=$(GLS_TOP) first" >&2; exit 1; }
	$(call NETLIST_CHECK,$(BUILD_DIR)/syn/$(GLS_TOP))
	@test -n "$(TECH_MODELS)" && test -r "$(TECH_MODELS)" || { echo "[sim] No Verilog cell" \
	  "models for $(TECH_NAME): set CELL_MODELS=<file.v>" >&2; exit 1; }
endif
ifneq ($(strip $(UVM)),)
	$(UVM_PREPARE)
endif
ifneq ($(strip $(SW)),)
	$(COSIM_PREPARE)
endif
ifneq ($(strip $(PROG)),)
	$(PROG_PREPARE)
endif
ifneq ($(strip $(UVM)),)
	$(SIM_UVM_PREPARE)
endif
	@mkdir -p $(SIM_RUN_DIR)
ifeq ($(GLS),1)
	@$(PYTHON) $(PROJ_ROOT)/scripts/sim/gls_pkgs.py $(RTL_FLIST_$(SIM_BLOCK)) > $(SIM_RUN_DIR)/gls_pkgs.f
ifeq ($(SDF),1)
	@test -r "$(SDF_FILE)" || { echo "[sim] No SDF $(SDF_FILE)" >&2; exit 1; }
	cd $(SIM_RUN_DIR) && xmsdfc -output $(GLS_TOP).sdf.X $(abspath $(SDF_FILE)) > xmsdfc.log
	@printf 'COMPILED_SDF_FILE = "%s",\nSCOPE = %s,\nMTM_CONTROL = "MAXIMUM",\nLOG_FILE = "sdf.log";\n' \
	  "$(SIM_RUN_DIR)/$(GLS_TOP).sdf.X" "$(SDF_SCOPE)" > $(SIM_RUN_DIR)/sdf.cmd
endif
endif
	$(call SIM_RUN,$(if $(strip $(UVM)),$(SIM_UVM_ENV)) $(XRUN) $(SIM_ARGS),xrun.log)

gls:
	@$(MAKE) --no-print-directory sim GLS=1

# ---- Coverage analysis (Cadence IMC) ------------------------------------------------------------
#
# Opens an IMC coverage database (GUI by default, or interactive CLI with GUI=0), or prints the
# merged/single-run text reports (cov-report):
#   make cov BLOCK=top TIER=nightly            # merged regression DB in IMC GUI
#   make cov BLOCK=top TIER=nightly GUI=0      # interactive IMC CLI (no X11 needed)
#   make cov UVM=top TEST=soc_dma_3d_test      # single run (after make sim ... COV=1)
#   make cov-report BLOCK=top TIER=nightly     # print DUT summary + uncovered bins in terminal

COV_BLOCK   = $(or $(REGRESS_BLOCK),$(BLOCK))
COV_REG_DIR = $(firstword $(wildcard $(BUILD_DIR)/cov/$(SIM)/$(COV_BLOCK)/$(TIER)/$(COV_BLOCK) \
                                     $(BUILD_DIR)/cov/$(SIM)/all/$(TIER)/$(COV_BLOCK)))
COV_SINGLE  = $(if $(strip $(TB)$(UVM)$(SW)),1)
COV_RUN_DB  = $(firstword $(wildcard $(SIM_RUN_DIR)/cov_work/scope/$(SIM_NAME) \
                                     $(filter-out %/icc*,$(wildcard $(SIM_RUN_DIR)/cov_work/*/*))))
COV_LOAD_DB = $(or $(strip $(COV_DB)),$(if $(COV_SINGLE),$(COV_RUN_DB),$(if $(COV_REG_DIR),$(COV_REG_DIR)/merged)))
COV_RF_BLK  = $(if $(COV_SINGLE),$(SIM_BLOCK),$(COV_BLOCK))
IMC_REFINE  = $(or $(strip $(COV_REFINE)),$(wildcard $(PROJ_ROOT)/verif/uvm/$(COV_RF_BLK)/$(COV_RF_BLK).vRefine))
IMC_MODE    = $(if $(filter 0,$(if $(filter command line environment override,$(origin GUI)),$(GUI),1)),-batch,-gui)

define COV_CHECK_DB
	@if [ -z "$(strip $(COV_LOAD_DB))" ] || [ ! -d "$(COV_LOAD_DB)" ]; then \
	  echo "[cov] No IMC coverage database found." >&2; \
	  if [ -n "$(COV_SINGLE)" ]; then \
	    echo "[cov] Run simulation with COV=1 first, e.g.:" >&2; \
	    echo "[cov]   make sim $(if $(UVM),UVM=$(UVM) TEST=$(TEST),$(if $(SW),SW=$(SW),TB=$(TB))) COV=1" >&2; \
	  else \
	    echo "[cov] Run regression with COV=1 first, e.g.:" >&2; \
	    echo "[cov]   make regress BLOCK=$(COV_BLOCK) TIER=$(TIER) COV=1 JOBS=4" >&2; \
	  fi; \
	  avail=$$(find $(BUILD_DIR)/cov/$(SIM) -maxdepth 4 -type d -name merged 2>/dev/null | sort); \
	  if [ -n "$$avail" ]; then \
	    echo "[cov] Available merged databases:" >&2; \
	    echo "$$avail" | sed 's/^/[cov]   /' >&2; \
	  fi; \
	  exit 1; \
	fi
endef

cov:
	$(COV_CHECK_DB)
	@command -v "$(IMC)" >/dev/null 2>&1 || \
	  { echo "[cov] $(IMC) not found in PATH (Cadence IMC)" >&2; exit 1; }
	@echo "[cov] Loading $(COV_LOAD_DB) in IMC ($(IMC_MODE))"
	$(IMC) $(IMC_MODE) -licqueue -load $(COV_LOAD_DB) $(if $(IMC_REFINE),-load_refinement $(IMC_REFINE))

cov-report:
	$(COV_CHECK_DB)
	@if [ -n "$(strip $(COV_DB))" ] || [ -n "$(COV_SINGLE)" ]; then \
	  out=$$(if [ -n "$(COV_SINGLE)" ]; then echo "$(SIM_RUN_DIR)/cov_report"; else echo "$(dir $(abspath $(COV_LOAD_DB)))report"; fi); \
	  if [ -n "$(COV_SINGLE)" ]; then \
	    $(PYTHON) $(PROJ_ROOT)/scripts/sim/cov_merge.py --out "$$out" \
	      $(if $(IMC_REFINE),--refine $(IMC_REFINE)) "$(SIM_RUN_DIR)"; \
	  else \
	    $(IMC) -licqueue -execcmd "load -run $(COV_LOAD_DB); $(if $(IMC_REFINE),load -refinement $(IMC_REFINE); )report -summary -inst -cumulative on -local off -metrics all; exit"; \
	  fi; \
	else \
	  if [ -s "$(COV_REG_DIR)/dut_summary.txt" ]; then \
	    echo "=== DUT & Functional Summary ($(COV_REG_DIR)/dut_summary.txt) ==="; \
	    cat "$(COV_REG_DIR)/dut_summary.txt"; \
	  elif [ -s "$(COV_REG_DIR)/summary.txt" ]; then \
	    echo "=== Coverage Summary ($(COV_REG_DIR)/summary.txt) ==="; \
	    cat "$(COV_REG_DIR)/summary.txt"; \
	  fi; \
	  if [ -s "$(COV_REG_DIR)/uncovered.txt" ]; then \
	    echo ""; \
	    echo "=== Uncovered Functional Bins ($(COV_REG_DIR)/uncovered.txt) ==="; \
	    awk '/^Uncovered CoverGroup Detail Report/{p=1} p' "$(COV_REG_DIR)/uncovered.txt"; \
	  fi; \
	  echo ""; \
	  echo "[cov] Full reports in $(COV_REG_DIR):"; \
	  echo "[cov]   dut_summary.txt, summary.txt, functional.txt, uncovered.txt, assertions.txt, html/index.html"; \
	  echo "[cov] Interactive IMC: make cov BLOCK=$(COV_BLOCK) TIER=$(TIER) [GUI=0]"; \
	fi
