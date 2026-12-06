// Peripherals on the control bus: the machine timer and the GPIO. They import soc_pkg
// (rtl/common/common.f) and the GPIO uses prim_flop_2sync (the primitive list): list them first.
${PROJ_ROOT}/rtl/periph/periph_timer.sv
${PROJ_ROOT}/rtl/periph/periph_gpio.sv
