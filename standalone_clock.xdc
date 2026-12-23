# Standalone core timing model: 100 MHz, illustrative 2 ns external I/O delays.
# This is NOT a ZedBoard pinout or complete board-level constraint set.
create_clock -period 10.000 -name clk -waveform {0.000 5.000} [get_ports clk]
set_input_delay -clock clk 2.000 [get_ports -filter {DIRECTION == IN && NAME != clk}]
set_output_delay -clock clk 2.000 [all_outputs]
