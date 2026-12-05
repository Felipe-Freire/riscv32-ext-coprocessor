# riscv-arch-test (ACT4) on rv32_core, included by the top-level Makefile. See README.md here.
#
#   make arch-test-elfs     build the self-checking ELFs with the framework (needs setup.sh's tools)
#   make arch-test JOBS=8   build them, then run every one on tb_rv32_core_cosim (Verilator)
#
# The framework runs from its submodule with $(RISCV)/bin first on the PATH, where setup.sh puts
# mise, Sail and GCC 15. Its ELFs go to $(ACT_WORK)/rv32-coproc/elfs, the run logs to
# $(BUILD_DIR)/arch-test/<test>.log, and the PASS/FAIL table to $(ACT_SUMMARY).

ACT_ROOT       := $(PROJ_ROOT)/vendor/riscv-arch-test
ACT_CONFIG     := $(PROJ_ROOT)/verif/arch-test/test_config.yaml
ACT_WORK       := $(BUILD_DIR)/arch-test/work
ACT_ELF_DIR    := $(ACT_WORK)/rv32-coproc/elfs
ACT_SUMMARY    := $(BUILD_DIR)/arch-test/summary.md
# Suites to build and run (comma-separated, e.g. I,Zicsr), and suites to leave out.
ACT_EXTENSIONS ?=
ACT_EXCLUDE    ?=
# Cycles before one test is declared hung.
ACT_TIMEOUT    ?= 2000000
ACT_ENV         = PATH="$(RISCV)/bin:$$PATH"

.PHONY: arch-test arch-test-elfs

# `make tests` generates the privileged test sources, which the submodule does not check in; it is
# stamped there, so later runs skip it.
arch-test-elfs:
	$(ACT_ENV) $(MAKE) --no-print-directory -C $(ACT_ROOT) tests
	$(ACT_ENV) $(MAKE) --no-print-directory -C $(ACT_ROOT) CONFIG_FILES=$(ACT_CONFIG) WORKDIR=$(ACT_WORK) \
	  EXTENSIONS=$(ACT_EXTENSIONS) EXCLUDE_EXTENSIONS=$(ACT_EXCLUDE)

arch-test: arch-test-elfs
	@mkdir -p $(BUILD_DIR)/verilator
	@flock $(BUILD_DIR)/verilator/tb_rv32_core_cosim.lock \
	  $(MAKE) --no-print-directory SIM=verilator TB=tb_rv32_core_cosim sim-build
	$(ACT_ENV) python3 $(PROJ_ROOT)/scripts/sim/arch_test.py --elf-dir $(ACT_ELF_DIR) \
	  --summary $(ACT_SUMMARY) --suites "$(ACT_EXTENSIONS)" --exclude "$(ACT_EXCLUDE)" \
	  --jobs $(JOBS) --timeout $(ACT_TIMEOUT)
