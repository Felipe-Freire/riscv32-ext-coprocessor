# Make fragment of the core environment, included by scripts/sim/sim.mk when UVM=core.
#
# The scoreboard steps Spike through DPI-C, so the run needs build/models/libspike_cosim.so, built
# here on demand from verif/models against the Spike installed in $(RISCV) (default .venv/riscv).
# Xcelium puts its own libstdc++ first, older than the one Spike and the Boost/ICU libraries of
# $(EDA) need, so the simulator runs with the EDA env's (or the system's) preloaded.

SPIKE_COSIM_LIB = $(BUILD_DIR)/models/libspike_cosim.so
CORE_LIBSTDCXX  = $(if $(wildcard $(EDA)/lib/libstdc++.so.6),$(EDA)/lib/libstdc++.so.6,$(shell g++ -print-file-name=libstdc++.so.6))

SIM_UVM_ENV  = LD_PRELOAD=$(CORE_LIBSTDCXX)
SIM_UVM_ARGS = -sv_lib $(SPIKE_COSIM_LIB)

define SIM_UVM_PREPARE
	@test -n "$(SW)" || \
	  { echo "[sim] UVM=core runs a program: add SW=<program> (see make sim-list)" >&2; exit 1; }
	@mkdir -p $(BUILD_DIR)/models
	@flock $(BUILD_DIR)/models/.lock $(MAKE) --no-print-directory -C $(PROJ_ROOT)/verif/models \
	  OUT=$(BUILD_DIR)/models SPIKE_PREFIX=$(RISCV) > $(BUILD_DIR)/models/build.log 2>&1 || \
	  { cat $(BUILD_DIR)/models/build.log; echo "[sim] FAIL: libspike_cosim.so did not build" >&2; exit 1; }
endef
