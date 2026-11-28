// Interconnect: bus_top and the modules it instantiates, and the fetch demux of the core. Needs vendor/common_cells.f, vendor/axi.f
// and rtl/common/common.f (soc_pkg) first.
${PROJ_ROOT}/rtl/bus/bus_axi_xbar.sv
${PROJ_ROOT}/rtl/bus/bus_obi2axi.sv
${PROJ_ROOT}/rtl/bus/bus_obi_demux.sv
${PROJ_ROOT}/rtl/bus/bus_fetch_demux.sv
${PROJ_ROOT}/rtl/bus/bus_top.sv
