# Run in a scratch directory with the staged rtl directory as the sole argument.
set rtl [file normalize [lindex $argv 0]]
create_project -in_memory -part xczu19eg-ffvc1760-2-i
read_verilog -sv [file join $rtl QwenStateDmaWide.sv]
read_verilog -sv [file join $rtl QwenKvCacheFp32.sv]
synth_design -mode out_of_context -top QwenKvCacheFp32 -part xczu19eg-ffvc1760-2-i -generic CONTEXT_BITS=14
create_clock -name cache_clk -period 5 [get_ports clk]
opt_design
place_design
route_design
report_utilization -file cache_util.rpt
report_timing_summary -file cache_timing.rpt
report_route_status -file cache_route.rpt
set setup [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set hold [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
set ram [llength [get_cells -hier -filter {REF_NAME =~ RAMB*}]]
puts "CACHE_OOC context_bits=14 setup_ns=$setup hold_ns=$hold RAMB_primitives=$ram"
