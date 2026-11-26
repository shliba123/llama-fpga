# Read firmware progress from OCM during a full prompt, without halting a core.
if {$argc != 2} {error "watch_position.tcl RUNNER_TCL RESULT_DIRECTORY"}
lassign $argv runner result
set f [open $runner r]
set source_text [read $f]
close $f
foreach name {position layer phase active error} {
    if {![regexp "\\m$name (0x\[0-9a-f\]+)" $source_text -> address($name)]} {
        error "Missing ELF-derived symbol $name"
    }
}
source /opt/ssd/llama-fpga-z19-qwen35-int4-20261105/hardware_int4_001/cold_helpers_001.tcl
connect -url tcp:127.0.0.1:3122
after 300
select_z19 PSU
if {[read32 0x500000004]!=0x51333563 || [read32 0xffcc100c]!=0x44c121c5} {error "Wrong accelerator or board"}
set deadline [clock milliseconds]
while {![file exists [file join $result prefill_16384.json]] && ![file exists [file join $result observer.stop]]} {
    if {[clock milliseconds]>=$deadline} {
        set values {}
        foreach name {active position layer phase error} {lappend values [read32 $address($name)]}
        puts "PREFILL_SAMPLE [clock milliseconds] [join $values { }]"
        flush stdout
        set deadline [expr {[clock milliseconds]+60000}]
    }
    after 1000
}
disconnect
