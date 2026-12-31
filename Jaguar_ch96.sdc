# The PSRAM engine has its own PLL. Request and reply toggles are
# synchronized and data remains stable until the other end acknowledges.
set_clock_groups -asynchronous -group [get_clocks {*|pll_psram|altera_pll_i|*|divclk}]
# Capture phase is selected by the dual-chip calibration sweep.
set_false_path -from [get_clocks {*|pll_psram|altera_pll_i|*|counter[1].output_counter|divclk}]
# Same static Numstick option as in Jaguar.sdc.
set_false_path -from [get_registers {*hps_io|status[85]*}]
