# Run from the platform directory. A routed checkpoint resumes at signoff.
if {$argc == 0} {
    open_project ./project/qwen35_platform.xpr
    set run [get_runs impl_1]
    set_property strategy Performance_ExplorePostRoutePhysOpt $run
    launch_runs $run -to_step route_design -jobs 4
    wait_on_run $run
    set run_dir [get_property DIRECTORY $run]
    set top [get_property TOP [current_fileset]]
    set checkpoint [file normalize [file join $run_dir ${top}_routed.dcp]]
    if {![file exists [file join $run_dir .route_design.end.rst]]} {
        error "route_design did not finish: [get_property STATUS $run]"
    }
    close_project
} elseif {$argc == 1} {
    set checkpoint [file normalize [lindex $argv 0]]
} else {
    error "Expected at most one routed checkpoint"
}
if {![file isfile $checkpoint]} {error "Missing routed checkpoint $checkpoint"}
open_checkpoint $checkpoint
foreach directive {AggressiveExplore Explore AggressiveExplore} {
    set setup [get_timing_paths -delay_type max -max_paths 1]
    set hold [get_timing_paths -delay_type min -max_paths 1]
    if {[get_property SLACK $setup]>=0 && [get_property SLACK $hold]>=0} {break}
    phys_opt_design -directive $directive
}
report_timing_summary -report_unconstrained -file native16k_routed_timing.rpt
report_utilization -hierarchical -file native16k_utilization.rpt
report_route_status -file native16k_route.rpt
set stream [open native16k_route.rpt r]
set route [read $stream]
close $stream
foreach {name var} {{# of routable nets} count {# of fully routed nets} full {# of nets with routing errors} failed} {
    if {![regexp [format {%s\.+\s*:\s*(\d+)} $name] $route -> $var]} {error "Missing routed statistic $name"}
}
if {$count <= 0 || $count != $full || $failed != 0} {error "Incomplete routing"}
report_cdc -file native16k_cdc.rpt
set positions [get_cells -hier -filter {IS_SEQUENTIAL && (NAME =~ *full_engine*position_reg* || NAME =~ *full_engine*last_reg*)}]
if {[llength $positions]} {
    report_timing -from $positions -max_paths 30 -file native16k_position_setup.rpt
    report_timing -delay_type min -to $positions -max_paths 30 -file native16k_position_hold.rpt
}
report_drc -file native16k_drc.rpt
if {[llength [get_drc_violations -quiet -filter {SEVERITY == Error || SEVERITY == "Critical Warning"}]]} {
    error "Review the routed design rule violations"
}
foreach delay {max min} {
    set worst [get_timing_paths -delay_type $delay -max_paths 1]
    if {![llength $worst] || [get_property SLACK $worst]<0} {error "Unclosed $delay timing"}
}
write_checkpoint -force native16k_routed.dcp
write_bitstream -force qwen35_native64_16k.bit
puts QWEN_NATIVE64_16K_BITSTREAM_COMPLETE
