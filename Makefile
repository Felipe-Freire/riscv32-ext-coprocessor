# Top-level entry point. Run `make help` (or help-sim / help-syn / help-sw / help-all).

export PROJ_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
BUILD_DIR        ?= $(PROJ_ROOT)/build

.DEFAULT_GOAL := help
.PHONY: clean

# Block registry (BLOCKS, RTL_TOP_*, RTL_FLIST_*, SIM_FLIST_*)
include $(PROJ_ROOT)/rtl/blocks.mk

# Environment & technology
include $(PROJ_ROOT)/scripts/venv.mk
include $(PROJ_ROOT)/syn/tech/tech.mk
include $(PROJ_ROOT)/syn/tech/freepdk45/freepdk45.mk
include $(PROJ_ROOT)/syn/tech/openram45/openram45.mk

# Flows: synthesis, STA, software, simulation & compliance
include $(PROJ_ROOT)/syn/syn.mk
include $(PROJ_ROOT)/syn/sta.mk
include $(PROJ_ROOT)/sw/sw.mk
include $(PROJ_ROOT)/scripts/sim/sim.mk
include $(PROJ_ROOT)/verif/arch-test/arch-test.mk

# CLI help
include $(PROJ_ROOT)/scripts/help.mk

clean:
	rm -rf $(BUILD_DIR)
