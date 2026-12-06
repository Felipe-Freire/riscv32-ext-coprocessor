// UVM environment of dma_top. Compile after RTL_FLIST_dma (rtl/dma/dma.f).
-f ${PROJ_ROOT}/verif/uvm/agents/axil_agent/axil_agent.f
-f ${PROJ_ROOT}/verif/uvm/agents/axi_agent/axi_agent.f
-f ${PROJ_ROOT}/verif/uvm/agents/axis_agent/axis_agent.f
+incdir+${PROJ_ROOT}/verif/uvm/dma/env
+incdir+${PROJ_ROOT}/verif/uvm/dma/seq
+incdir+${PROJ_ROOT}/verif/uvm/dma/tests
${PROJ_ROOT}/verif/uvm/dma/tb/dma_tb_if.sv
${PROJ_ROOT}/verif/uvm/dma/tb/dma_sva.sv
${PROJ_ROOT}/verif/uvm/dma/env/dma_env_pkg.sv
${PROJ_ROOT}/verif/uvm/dma/seq/dma_seq_pkg.sv
${PROJ_ROOT}/verif/uvm/dma/tests/dma_test_pkg.sv
${PROJ_ROOT}/verif/uvm/dma/tb/tb_dma.sv
