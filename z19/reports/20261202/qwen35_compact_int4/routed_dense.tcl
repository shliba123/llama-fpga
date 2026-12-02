# Run after the complete Z19 design has routed, using its written checkpoint.
lassign $argv checkpoint report
open_checkpoint $checkpoint
set out [open $report w]
foreach {label names} {
    geometry {*row_beats_reg* *stripe_beats_reg* *total_beats_reg* *stride_reg*}
    header   {*scales_reg* *invalid_scale_reg* *nonzero_scale_reg*}
    flow     {*head_valid_reg* *pipe_valid_reg* *credits_reg* *mc_reg*}
} {
    set filters {}
    foreach name $names {lappend filters "NAME =~ *int4_path.engine*$name"}
    set cells [get_cells -hier -quiet -filter "IS_SEQUENTIAL && ([join $filters { || }])"]
    puts $out [list $label registers [llength $cells]]
    if {![llength $cells]} {error "No sequential endpoints for $label"}
    foreach type {max min} {
        set p [get_timing_paths -quiet -to $cells -delay_type $type -max_paths 1]
        if {![llength $p]} {error "Missing timed path to $label"}
        puts $out [list $label $type [get_property SLACK $p] [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p]]
    }
}
close $out
close_design
