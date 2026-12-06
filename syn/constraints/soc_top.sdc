# soc_top: the clocks of coproc_top, which holds the only clock-domain crossing of the SoC (clk_i
# and clk_acc_i, unrelated, meeting only in its CDC cells), and the I/O of the SoC.
#
#   rst_ni     asynchronous; prim_rst_sync releases it on clk_i and coproc_top on clk_acc_i, so the
#              port is a false path (default.sdc) and the synchronized resets are timed from their
#              synchronizer flops (recovery and removal).
#   gpio_i     asynchronous: it only reaches the first flop of the two-flop synchronizer of
#              periph_gpio, so it is not timed.
#   gpio_o     registered (GPIO_OUT), needed at 30 % of the period as every output (default.sdc).

source $::env(PROJ_ROOT)/syn/constraints/coproc_top.sdc

set gpio_in [get_ports -quiet gpio_i*]
if {[sizeof_collection $gpio_in] > 0} {
  set_false_path -from $gpio_in
}
