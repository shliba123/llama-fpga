# PS-only Z19 inference through the PSU/DAP. All addresses refer to model DDR.
# Keep the A53 cores stopped; host software supplies weights and token IDs.
set serial 210512180081
set ctrl 0x500000000

proc select_z19 {name} {
    global serial
    set found {}
    foreach p [targets -target-properties] {
        if {[dict exists $p jtag_cable_serial] &&
            [dict get $p jtag_cable_serial] eq $serial && [dict get $p name] eq $name} {
            lappend found [dict get $p target_id]
        }
    }
    if {[llength $found] != 1} {error "Expected one $name on Z19 cable $serial"}
    targets [lindex $found 0]
}

proc read32 {address} {
    expr {wide([lindex [mrd -force -value $address] 0]) & 0xffffffff}
}

proc connect_z19 {} {
    global serial ctrl
    connect -url tcp:127.0.0.1:3122
    after 1000
    set found {}
    foreach p [targets -target-properties] {
        if {[dict exists $p jtag_cable_serial] &&
            [dict get $p jtag_cable_serial] eq $serial &&
            [dict get $p name] eq "PL" && [dict get $p jtag_device_name] eq "xczu19"} {
            lappend found [dict get $p jtag_device_id]
        }
    }
    if {[llength $found] != 1} {error "Z19 identity mismatch"}
    jtag targets [lindex $found 0]
    for {set core 0} {$core < 4} {incr core} {
        select_z19 "Cortex-A53 #$core"
        if {![string match {Stopped:*} [state]]} {error "A53 core $core must be stopped"}
    }
    select_z19 PSU
    foreach {offset expected} {0x44 77 0x48 16384 0x54 2} {
        if {[read32 [expr {$ctrl + $offset}]] != $expected} {error "Wrong PS-only image/CSR"}
    }
    if {([read32 0xfd070004] & 7) != 1} {error "PS DDR is not ready"}
}

proc reset_accel {} {
    global ctrl
    mwr -force [expr {$ctrl + 0xc0}] 1
    after 100
    foreach offset {4 0x20 0x4c 0x50} {
        if {[read32 [expr {$ctrl + $offset}]] != 0} {error "Accelerator reset failed"}
    }
}

proc binary_read {path} {
    set f [open $path rb]
    set data [read $f]
    close $f
    return $data
}

proc benchmark {path} {
    set expected [binary_read $path]
    set bytes [string length $expected]
    if {$bytes != 1048576} {error "Benchmark requires exactly 1 MiB"}
    reset_accel
    foreach frequency {10000000 15000000 30000000} {
        puts "JTAG_FREQUENCY [jtag frequency $frequency]"
        set start [clock milliseconds]
        mwr -force -bypass-cache-sync -bin -file $path 0x800000000 [expr {$bytes / 4}]
        set write_ms [expr {[clock milliseconds] - $start}]
        set start [clock milliseconds]
        mrd -force -bin -file benchmark_read.bin 0x800000000 [expr {$bytes / 4}]
        set read_ms [expr {[clock milliseconds] - $start}]
        if {[binary_read benchmark_read.bin] ne $expected} {error "JTAG data mismatch at $frequency"}
        puts "JTAG_TRANSFER_PASS frequency=$frequency bytes=$bytes write_ms=$write_ms read_ms=$read_ms"
        flush stdout
    }
}

proc main {} {
    global argv argc
    if {$argc != 2 || [lindex $argv 0] ne "benchmark"} {
        error "inference_jtag.tcl benchmark DATA_1MIB"
    }
    connect_z19
    benchmark [lindex $argv 1]
    disconnect
}

if {![info exists ::inference_library_only]} {
if {[catch {main} message options]} {
    puts stderr "INFERENCE_JTAG_FAIL: $message"
    puts stderr [dict get $options -errorinfo]
    catch {disconnect}
    exit 1
}
exit 0
}
