# Make part of the soc_top UVM environment, included by scripts/sim/sim.mk for UVM=top.
#
# The program each test runs (PROG= overrides it where the test allows: soc_program_test and
# soc_cosim_test run any program of sw/tests), built with PLATFORM=soc. And the Spike
# co-simulation of top_cosim: a shared library of verif/models/riscv on the Spike of
# make riscv-tools, loaded by xrun with -sv_lib.

TOP_PROG_soc_boot_test        := soc_boot
TOP_PROG_soc_program_test     := sum
TOP_PROG_soc_cosim_test       := soc_timer
TOP_PROG_soc_matmul_poll_test := soc_matmul
TOP_PROG_soc_matmul_irq_test  := soc_matmul
TOP_PROG_soc_watchdog_test    := soc_watchdog
TOP_PROG_soc_concurrent_test  := soc_concurrent
TOP_PROG_soc_faults_test      := soc_faults
TOP_PROG_soc_timer_test       := soc_timer
TOP_PROG_soc_gpio_test        := soc_gpio
TOP_PROG_soc_dma_err_test     := soc_dma_err
TOP_PROG_soc_dma_3d_test      := soc_dma_3d
TOP_PROG_soc_dma_zero_len_test := soc_dma_zero_len
TOP_PROG_soc_bus_stress_test  := soc_bus_stress
TOP_PROG_soc_irq_stress_test  := soc_irq_stress
TOP_PROG_soc_cop_stress_test  := soc_cop_stress
TOP_PROG_soc_reset_test       := soc_reset
TOP_PROG_soc_gpio_ext_test    := soc_gpio_ext
TOP_PROG_soc_l2_bank_stress_test := soc_l2_bank_stress

PROG ?= $(TOP_PROG_$(TEST))

COSIM_LIB   = $(BUILD_DIR)/cosim/libspike_cosim.so
COSIM_SRCS := $(addprefix $(PROJ_ROOT)/verif/models/,riscv/spike_cosim.cc riscv/spike_cosim_dpi.cc \
                memory_device/memory_device.cc)
COSIM_HDRS := $(wildcard $(PROJ_ROOT)/verif/models/riscv/*.h $(PROJ_ROOT)/verif/models/memory_device/*.h)
# svdpi.h of the simulator: <install>/tools.lnx86/include, two levels above bin/64bit/xrun.
SVDPI_INC  ?= $(abspath $(dir $(realpath $(firstword $(shell which $(XRUN) 2>/dev/null))))/../../include)

SIM_UVM_PREPARE = @$(MAKE) --no-print-directory UVM=top cosim-lib
SIM_UVM_ARGS    = -sv_lib $(COSIM_LIB)
# Spike links the Boost and ICU of the EDA env, which need a newer libstdc++ than the one the
# simulator runs with: the env's, which is backward compatible, is loaded first.
SIM_UVM_ENV     = LD_PRELOAD=$(EDA)/lib/libstdc++.so.6

.PHONY: cosim-lib

cosim-lib: $(COSIM_LIB)

$(COSIM_LIB): $(COSIM_SRCS) $(COSIM_HDRS) $(PROJ_ROOT)/verif/uvm/top/top.mk
	@test -r "$(RISCV)/lib/libriscv.so" || { echo "[sim] No Spike library in $(RISCV)/lib: run make riscv-tools" >&2; exit 1; }
	@test -r "$(SVDPI_INC)/svdpi.h" || { echo "[sim] No svdpi.h in $(SVDPI_INC): set SVDPI_INC" >&2; exit 1; }
	@mkdir -p $(dir $@)
	@echo "[sim] Spike co-simulation library -> $@"
	@g++ -std=c++20 -O2 -fPIC -shared -I$(PROJ_ROOT)/verif/models/riscv \
	  -I$(PROJ_ROOT)/verif/models/memory_device -I$(RISCV)/include -I$(SVDPI_INC) $(COSIM_SRCS) \
	  -L$(RISCV)/lib -Wl,-rpath,$(RISCV)/lib -lriscv -o $@
