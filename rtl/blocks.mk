# Block registry: default top module, RTL file lists (vendor IP first), and optional
# testbench-only file lists (SIM_FLIST_<block>, never read by synthesis).
#
# Lists referencing $(PRIM_FLIST) use late expansion (=) so each flow resolves its own SRAM
# primitives (generic arrays for RTL simulation, OpenRAM macros for synthesis/STA/GLS).

BLOCKS := prim core coproc dma bus mem periph top

# Shared vendor / VIP file-list bundles
FLIST_CELLS   := $(PROJ_ROOT)/vendor/common_cells.f
FLIST_AXI     := $(FLIST_CELLS) $(PROJ_ROOT)/vendor/axi.f $(PROJ_ROOT)/rtl/common/common.f
FLIST_BUS_VIP := $(PROJ_ROOT)/vendor/common_verification.f $(PROJ_ROOT)/vendor/axi_sim.f \
                 $(PROJ_ROOT)/verif/assertions/bus.f

# ---- Primitives ---------------------------------------------------------------------------------
RTL_TOP_prim     := prim_ram_1p
RTL_FLIST_prim    = $(PRIM_FLIST)

# ---- RV32I + Zicsr core -------------------------------------------------------------------------
RTL_TOP_core     := rv32_core
RTL_FLIST_core   := $(PROJ_ROOT)/rtl/core/core.f

# ---- 8x8 systolic coprocessor -------------------------------------------------------------------
RTL_TOP_coproc   := coproc_top
RTL_FLIST_coproc  = $(FLIST_CELLS) $(PRIM_FLIST) $(PROJ_ROOT)/rtl/coproc/coproc.f

# ---- 3-channel 3D DMA (tb_dma_coproc runs DMA against coproc_top) -------------------------------
RTL_TOP_dma      := dma_top
RTL_FLIST_dma    := $(PROJ_ROOT)/rtl/dma/dma.f
SIM_FLIST_dma     = $(FLIST_CELLS) $(PRIM_FLIST) $(PROJ_ROOT)/rtl/coproc/coproc.f

# ---- Interconnect & bridges ---------------------------------------------------------------------
RTL_TOP_bus      := bus_top
RTL_FLIST_bus    := $(FLIST_AXI) $(PROJ_ROOT)/rtl/bus/bus.f
SIM_FLIST_bus    := $(FLIST_BUS_VIP)

# ---- Memories (TCMs, L2 banks, Boot ROM; tb_mem_fetch uses rtl/bus fetch demux) -----------------
RTL_TOP_mem      := mem_tcm
RTL_FLIST_mem     = $(FLIST_AXI) $(PRIM_FLIST) $(PROJ_ROOT)/rtl/mem/mem.f
SIM_FLIST_mem    := $(FLIST_BUS_VIP) $(PROJ_ROOT)/rtl/bus/bus.f

# ---- Peripherals (timer, GPIO) ------------------------------------------------------------------
RTL_TOP_periph   := periph_timer
RTL_FLIST_periph  = $(FLIST_AXI) $(PRIM_FLIST) $(PROJ_ROOT)/rtl/periph/periph.f

# ---- SoC top ------------------------------------------------------------------------------------
RTL_TOP_top      := soc_top
RTL_FLIST_top    := $(PROJ_ROOT)/rtl/rtl.f
SIM_FLIST_top    := $(FLIST_BUS_VIP)
