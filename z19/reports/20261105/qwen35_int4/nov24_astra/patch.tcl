source /opt/ssd/llama-fpga-z19-qwen35-int4-20261105/hardware_int4_001/cold_helpers_001.tcl

proc file_sha {path} {
    return [lindex [exec sha256sum $path] 0]
}

proc capture {address size path} {
    mrd -force -bin -file $path $address [expr {$size / 4}]
    if {[file size $path] != $size} {error "Short DDR read at $address"}
    return [file_sha $path]
}

proc require_idle_board {} {
    global serial
    connect -url tcp:127.0.0.1:3122
    set devices {}
    foreach p [targets -target-properties] {
        if {[dict exists $p jtag_cable_serial] && [dict get $p jtag_cable_serial] eq $serial &&
            [dict get $p name] eq "PL" && [dict get $p jtag_device_name] eq "xczu19"} {
            lappend devices [dict get $p jtag_device_id]
        }
    }
    if {[llength $devices] != 1} {error "Exact Z19 missing"}
    jtag targets [lindex $devices 0]
    puts "JTAG_HZ [jtag frequency 15000000]"
    select_z19 PSU
    foreach {address expected} {0xffcc100c 0x44c121c5 0xffcc1010 0x013a5543 0xffcc1014 0x40000000
                               0xfd070000 0x81040410 0x500000004 0x51333533} {
        if {[read32 $address] != $expected} {error "Unexpected board register at $address"}
    }
    if {([read32 0x500000000] & 13) != 8 || ([read32 0xfd070004] & 7) != 1} {
        error "Compute or DDR unavailable"
    }
    for {set i 0} {$i < 4} {incr i} {
        select_z19 "Cortex-A53 #$i"
        if {![string match {Stopped:*} [state]]} {stop}
        if {![string match {Stopped:*} [state]]} {error "A53 failed to halt"}
    }
    select_z19 PSU
    set start [clock milliseconds]
    while {[read32 0xfd0703fc] != 0 || ([read32 0xfd070308]&0x36000000) != 0x36000000} {
        if {[clock milliseconds] - $start > 3000} {error "DDR traffic still active"}
        after 10
    }
}

proc patch_model {table patchdir out mode} {
    if {$mode ni {apply restore}} {error "Choose apply or restore"}
    source $table
    set required [dict create layer15_core0 0x2ac13800 layer15_core1 0x4ac13800 layer19_core0 0x2c4f8400 layer19_core1 0x4c4f8400]
    if {[llength $extents] != 4} {error "Expected four DDR extents"}
    set staged {}
    foreach row $extents {
        lassign $row name address n original edited
        if {![dict exists $required $name] || [dict get $required $name] != $address || $n != 1146880} {
            error "Unexpected extent $name"
        }
        dict unset required $name
        set base [file join $patchdir ${name}_base.bin]
        set changed [file join $patchdir ${name}_edited.bin]
        if {[file size $base] != $n || [file size $changed] != $n ||
            [file_sha $base] ne $original || [file_sha $changed] ne $edited} {error "Invalid source $name"}
        if {$mode eq "apply"} {
            lappend staged [list $name $address $n $original $edited $changed]
        } else {
            lappend staged [list $name $address $n $edited $original $base]
        }
    }
    require_idle_board
    set originals [dict create]
    foreach row $staged {
        lassign $row name address n from to source
        set digest [capture $address $n [file join $out ${name}_before.bin]]
        if {$digest ne $from && $digest ne $to} {error "DDR preimage mismatch $name $digest"}
        dict set originals $name $digest
        puts "BEFORE $name $digest"
        flush stdout
    }
    set attempted {}
    if {[catch {
        foreach row $staged {
            lassign $row name address n from to source
            if {[dict get $originals $name] ne $to} {
                lappend attempted $row
                mwr -force -bypass-cache-sync -bin -file $source $address [expr {$n / 4}]
            }
            if {[capture $address $n [file join $out ${name}_after.bin]] ne $to} {error "Write check failed at $name"}
            puts "AFTER $name $to"
            flush stdout
        }
        foreach row $staged {
            lassign $row name address n from to source
            if {[capture $address $n [file join $out ${name}_retention.bin]] ne $to} {error "Retention failed at $name"}
            puts "RETENTION $name $to"
        }
    } reason]} {
        foreach row $attempted {
            lassign $row name address n
            set saved [file join $out ${name}_before.bin]
            mwr -force -bypass-cache-sync -bin -file $saved $address [expr {$n / 4}]
            if {[capture $address $n [file join $out ${name}_recovered.bin]] ne [dict get $originals $name]} {
                error "Could not recover $name after $reason"
            }
        }
        puts "PREIMAGES_RESTORED"
        error $reason
    }
    puts "ALL_FOUR_DDR_EXTENTS_VERIFIED $mode"
}

if {$argc != 4} {error "patch.tcl TABLE PATCH_DIRECTORY READBACK_DIRECTORY apply|restore"}
if {[catch {patch_model {*}$argv} reason detail]} {
    puts stderr [dict get $detail -errorinfo]
    catch {disconnect}
    exit 1
}
disconnect
exit
