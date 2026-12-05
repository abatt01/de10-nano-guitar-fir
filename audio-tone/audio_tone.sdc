create_clock -name board_clock -period 20.000 [get_ports clk_50]
derive_pll_clocks
derive_clock_uncertainty

# SW0 is asynchronous and feeds the first stage of a synchronizer.
set_false_path -from [get_ports sw0]

set_false_path -from [get_ports sw1]
