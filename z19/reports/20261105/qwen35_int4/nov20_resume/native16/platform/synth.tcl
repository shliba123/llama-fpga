set_param general.maxThreads 4
create_project qwen35_platform ./project -part xczu19eg-ffvc1760-2-i
set_property verilog_define {QWEN_FAST_NORM} [current_fileset]
set src /opt/ssd/llama-fpga-z19-qwen3-06b-20261102/build_004/z19_system.srcs/sources_1/ip
foreach name {fp32mul8 fp32add11 fp32exp20 fp32div28 fp32rsqrt32} {import_ip -files $src/$name/$name.xci}
import_ip -files /opt/ssd/llama-fpga-z19-qwen35-08b-20261104/log_ip_001/project/qwen_log.srcs/sources_1/ip/qwen_fp32log/qwen_fp32log.xci
import_ip -files /opt/ssd/llama-fpga-z19-qwen35-08b-20261104/norm_acc_ip_002/project/qwen_norm_acc.srcs/sources_1/ip/qwen_fp32norm_acc/qwen_fp32norm_acc.xci
foreach file [glob ../source_018/*.sv] {
 if {[file tail $file] ni {QwenFp32Sim.sv QwenFp32MathSim.sv QwenDenseDmaInt4Timing.sv QwenInt4Dot32Timing.sv}} {read_verilog -sv $file}
}
read_verilog ../source_018/QwenPlatform.v
source ../qwen35_platform_int4_bd_004.tcl
set bd [get_files */qwen35bd.bd]
generate_target all $bd
set wrapper [make_wrapper -files $bd -top]
add_files -norecurse $wrapper
set_property top qwen35bd_wrapper [current_fileset]
update_compile_order -fileset sources_1
write_hw_platform -fixed -force platform_no_bit.xsa
puts QWEN_PLATFORM_GENERATED
launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {error "Platform synthesis failed"}
open_run synth_1
report_timing_summary -file diagnostic_synth_timing.rpt
report_utilization -hierarchical -file diagnostic_synth_utilization.rpt
report_drc -file diagnostic_synth_drc.rpt
set diag [get_cells -hier -filter {NAME =~ *error_detail_reg* || NAME =~ *interface_detail_reg* || NAME =~ *diagnostic_pipe_reg* || NAME =~ *ingress_chunk_reg* || NAME =~ *ingress_header*reg*}]
puts "DIAGNOSTIC_CELL_COUNT [llength $diag]"
if {[llength $diag]<32} {error "Diagnostic registers missing"}
report_timing -to $diag -max_paths 40 -file diagnostic_synth_capture_paths.rpt
report_timing -from $diag -max_paths 40 -file diagnostic_synth_read_paths.rpt
report_high_fanout_nets -timing -load_types -max_nets 30 -file synth_high_fanout.rpt
write_checkpoint -force diagnostic_synth.dcp
puts NATIVE16_SYNTH_COMPLETE
exit
