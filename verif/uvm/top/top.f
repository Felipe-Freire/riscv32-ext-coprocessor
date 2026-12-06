// UVM environment of soc_top. Compile after the RTL (rtl/rtl.f) and the verification IP of the bus
// (SIM_FLIST_top). The coprocessor model is C++ compiled by xrun; the Spike co-simulation is a
// shared library built by verif/uvm/top/top.mk (-sv_lib).
-f ${PROJ_ROOT}/verif/uvm/agents/mem_model/mem_model.f
-f ${PROJ_ROOT}/verif/uvm/agents/obi_agent/obi_agent.f
-f ${PROJ_ROOT}/verif/uvm/agents/axi_agent/axi_agent.f
-f ${PROJ_ROOT}/verif/uvm/agents/axil_agent/axil_agent.f
-f ${PROJ_ROOT}/verif/uvm/agents/axis_agent/axis_agent.f
+incdir+${PROJ_ROOT}/verif/uvm/coproc/env
+incdir+${PROJ_ROOT}/verif/uvm/top/env
+incdir+${PROJ_ROOT}/verif/uvm/top/seq
+incdir+${PROJ_ROOT}/verif/uvm/top/tests
+incdir+${PROJ_ROOT}/rtl/mem
${PROJ_ROOT}/verif/assertions/soc_top_sva.sv
${PROJ_ROOT}/verif/models/coproc/coproc_model.cc
${PROJ_ROOT}/verif/models/coproc/coproc_model_pkg.sv
${PROJ_ROOT}/verif/models/riscv/spike_cosim_pkg.sv
${PROJ_ROOT}/verif/uvm/coproc/tb/coproc_tb_if.sv
${PROJ_ROOT}/verif/uvm/coproc/env/coproc_env_pkg.sv
${PROJ_ROOT}/verif/uvm/top/tb/top_tb_if.sv
${PROJ_ROOT}/verif/uvm/top/tb/top_bd_if.sv
${PROJ_ROOT}/verif/uvm/top/tb/top_fetch_if.sv
${PROJ_ROOT}/verif/uvm/top/tb/top_irq_if.sv
${PROJ_ROOT}/verif/uvm/top/tb/top_retire_if.sv
${PROJ_ROOT}/verif/uvm/top/env/top_env_pkg.sv
${PROJ_ROOT}/verif/uvm/top/tests/top_test_pkg.sv
${PROJ_ROOT}/verif/uvm/top/tb/tb_top.sv
