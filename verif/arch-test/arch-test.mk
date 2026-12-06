# riscv-arch-test (ACT4) on rv32_core, included by the top-level Makefile. See README.md here.
#
#   make arch-test JOBS=8                build the self-checking ELFs and run on Verilator (fast)
#   make arch-test SIM=xrun JOBS=8       run the ELFs on Xcelium
#   make arch-test COV=1 JOBS=8          run on Xcelium and merge IMC coverage -> build/cov/xrun/core/arch/
#   make arch-test-elfs                  only build the self-checking ELFs (needs make riscv-tools)
#
# Also runnable via regression lists:
#   make regress BLOCK=core TIER=arch [SIM=verilator|xrun] [COV=1] JOBS=8
#   make regress BLOCK=core TIER=uvm  COV=1 JOBS=8   (merges UVM + arch-test into 1 IMC DB)

ACT_ROOT       := $(PROJ_ROOT)/vendor/riscv-arch-test
ACT_CONFIG     := $(PROJ_ROOT)/verif/arch-test/test_config.yaml
ACT_WORK       := $(BUILD_DIR)/arch-test/work
ACT_ELF_DIR    := $(ACT_WORK)/rv32-coproc/elfs
ACT_SUMMARY    := $(BUILD_DIR)/arch-test/summary.md
ACT_COV_OUT    := $(BUILD_DIR)/cov/xrun/core/arch
ACT_CCF        := $(PROJ_ROOT)/verif/uvm/core/core.ccf
# Suites to build and run (comma-separated, e.g. I,Zicsr), and suites to leave out.
ACT_EXTENSIONS ?=
ACT_EXCLUDE    ?=
# Cycles before one test is declared hung.
ACT_TIMEOUT    ?= 2000000
ACT_ENV         = PATH="$(RISCV)/bin:$$PATH"

# Unify SIM=: explicit SIM= always wins; otherwise standalone `make arch-test` uses xrun when
# COV=1 and verilator (fast) by default.
ACT_SIM_EFF = $(if $(filter command line environment override,$(origin SIM)),$(SIM),$(if $(filter 1,$(COV)),xrun,verilator))

.PHONY: arch-test arch-test-elfs

# The submodule's default `elfs` target already depends on `tests` (stamped under WORKDIR/stamps),
# so a single make invocation generates any missing privileged test sources once and builds the ELFs.
arch-test-elfs:
	$(ACT_ENV) $(MAKE) --no-print-directory -C $(ACT_ROOT) CONFIG_FILES=$(ACT_CONFIG) WORKDIR=$(ACT_WORK) \
	  EXTENSIONS=$(ACT_EXTENSIONS) EXCLUDE_EXTENSIONS=$(ACT_EXCLUDE) JOBS=$(JOBS)

arch-test: arch-test-elfs
ifeq ($(ACT_SIM_EFF),verilator)
	@test "$(COV)" != "1" || \
	  { echo "[arch-test] COV=1 requires SIM=xrun (Verilator has no IMC coverage flow)" >&2; exit 1; }
	@mkdir -p $(BUILD_DIR)/verilator
	@flock $(BUILD_DIR)/verilator/tb_rv32_core_cosim.lock \
	  $(MAKE) --no-print-directory SIM=verilator TB=tb_rv32_core_cosim sim-build
endif
	$(ACT_ENV) $(PYTHON) $(PROJ_ROOT)/scripts/sim/arch_test.py --elf-dir $(ACT_ELF_DIR) \
	  --summary $(ACT_SUMMARY) --suites "$(ACT_EXTENSIONS)" --exclude "$(ACT_EXCLUDE)" \
	  --sim $(ACT_SIM_EFF) $(if $(filter 1,$(COV)),--cov --cov-file $(ACT_CCF) --cov-out $(ACT_COV_OUT)) \
	  --jobs $(JOBS) --timeout $(ACT_TIMEOUT)
