# SPDX-License-Identifier: Apache-2.0
#
# Builds libspike_cosim.so (riscv/ and memory_device/) for loading into a simulator with -sv_lib.
# `make sim UVM=core ...` builds it on demand into build/models through verif/uvm/core/core.mk;
# by hand:
#
#   make -C verif/models SPIKE_PREFIX=$PROJ_ROOT/.venv/riscv SVDPI_INCLUDE=$(xmroot)/tools/include
#
# SPIKE_PREFIX:  where Spike was installed with `make install` (make riscv-tools: .venv/riscv)
# SVDPI_INCLUDE: directory containing svdpi.h for your simulator
#   Xcelium:   $(xmroot)/tools/include
#   VCS:       $VCS_HOME/include
#   Questa:    $MTI_HOME/include
#   Verilator: $VERILATOR_ROOT/include/vltstd
# OUT:           output directory (default: build/models of the repository)

MODELS_DIR    := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
SPIKE_PREFIX  ?= $(abspath $(MODELS_DIR)/../../.venv/riscv)
SVDPI_INCLUDE ?= $(shell xmroot 2>/dev/null)/tools/include
OUT           ?= $(abspath $(MODELS_DIR)/../../build/models)

# Set here, not exported: make before 4.4 does not pass exported variables to $(shell).
PKG_CONFIG = PKG_CONFIG_PATH=$(SPIKE_PREFIX)/lib/pkgconfig:$$PKG_CONFIG_PATH pkg-config

CXX      ?= g++
CXXFLAGS ?= -O2 -g
CXXFLAGS += -std=c++20 -fPIC -Wall -Wextra \
            $(shell $(PKG_CONFIG) --cflags riscv-riscv) -I$(SVDPI_INCLUDE) \
            -I$(MODELS_DIR)/riscv -I$(MODELS_DIR)/memory_device
LDFLAGS  += -shared -Wl,-rpath,$(SPIKE_PREFIX)/lib
LDLIBS   += $(shell $(PKG_CONFIG) --libs riscv-riscv riscv-disasm)

SRCS := $(MODELS_DIR)/memory_device/memory_device.cc \
        $(MODELS_DIR)/riscv/spike_cosim.cc \
        $(MODELS_DIR)/riscv/spike_cosim_dpi.cc
HDRS := $(MODELS_DIR)/memory_device/memory_device.h \
        $(MODELS_DIR)/riscv/spike_cosim.h \
        $(MODELS_DIR)/riscv/spike_cosim_dpi.h
OBJS := $(patsubst %.cc,$(OUT)/%.o,$(notdir $(SRCS)))
LIB  := $(OUT)/libspike_cosim.so

vpath %.cc $(MODELS_DIR)/memory_device $(MODELS_DIR)/riscv

all: $(LIB)

$(LIB): $(OBJS)
	$(CXX) $(LDFLAGS) -o $@ $^ $(LDLIBS)

$(OUT)/%.o: %.cc $(HDRS)
	@test -r $(SPIKE_PREFIX)/lib/pkgconfig/riscv-riscv.pc || \
	  { echo "No Spike install in $(SPIKE_PREFIX): run make riscv-tools or set SPIKE_PREFIX" >&2; exit 1; }
	@test -r $(SVDPI_INCLUDE)/svdpi.h || \
	  { echo "No svdpi.h in $(SVDPI_INCLUDE): set SVDPI_INCLUDE" >&2; exit 1; }
	@mkdir -p $(OUT)
	$(CXX) $(CXXFLAGS) -c -o $@ $<

clean:
	rm -f $(OBJS) $(LIB)

.PHONY: all clean
