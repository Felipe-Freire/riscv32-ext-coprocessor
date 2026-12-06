// UVM environment of rv32_core. Compile after the RTL (rtl/core/core.f) with `define RVFI, and
// load the Spike library (build/models/libspike_cosim.so): core.mk does both for make sim.
-f ${PROJ_ROOT}/verif/uvm/agents/mem_model/mem_model.f
-f ${PROJ_ROOT}/verif/uvm/agents/ibus_agent/ibus_agent.f
-f ${PROJ_ROOT}/verif/uvm/agents/obi_agent/obi_agent.f
-f ${PROJ_ROOT}/verif/uvm/agents/irq_agent/irq_agent.f
-f ${PROJ_ROOT}/verif/uvm/agents/rvfi_agent/rvfi_agent.f
${PROJ_ROOT}/verif/models/riscv/spike_cosim_pkg.sv
+incdir+${PROJ_ROOT}/verif/uvm/core/env
+incdir+${PROJ_ROOT}/verif/uvm/core/seq
+incdir+${PROJ_ROOT}/verif/uvm/core/tests
${PROJ_ROOT}/verif/uvm/core/env/core_env_pkg.sv
${PROJ_ROOT}/verif/uvm/core/seq/core_seq_pkg.sv
${PROJ_ROOT}/verif/uvm/core/tests/core_test_pkg.sv
${PROJ_ROOT}/verif/uvm/core/tb/tb_core.sv
