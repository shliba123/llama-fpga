# XSCT board tests for the single authorized Z19 cable on host 85.
# program BIT [SHA256]: halt A53 cores and load PL through JTAG (volatile configuration).
# Omitted SHA256 retains the pinned 2026-10-12 image. New images require the
# explicitly reviewed digest; this script never derives its expected hash.
# init PSU_INIT_TCL: initialize PS from the matching XSA; CPUs remain stopped.
# test: sampled DDR data/address checks and accelerator CSR/reset checks.
# cpu ELF: run the OCM-resident A53 smoke test, then halt A53 #0 again.
# No Flash or SD writes; the DDR test overwrites only model-reserved locations.
set serial 210512180081
set server tcp:127.0.0.1:3122

proc select_z19 {name} {
    global serial
    set found {}
    foreach p [targets -target-properties] {
        if {[dict exists $p jtag_cable_serial] &&
            [dict get $p jtag_cable_serial] eq $serial && [dict get $p name] eq $name} {
            lappend found [dict get $p target_id]
        }
    }
    if {[llength $found] != 1} {error "Expected one $name on Z19 cable $serial; got $found"}
    targets [lindex $found 0]
}

proc read32 {address} {
    return [expr {wide([lindex [mrd -force -value $address] 0]) & 0xffffffff}]
}

proc snapshot {label} {
    select_z19 PSU
    puts "SNAPSHOT $label"
    foreach {name address count} {
        BOOT_MODE 0xFF5E0200 1
        DDR_MSTR_STAT 0xFD070000 2
        DDR_ADDRMAP 0xFD070200 12
        DDR_PGSR 0xFD080030 3
        PL0_CLOCK 0xFF5E00C0 1
        PLL_STATUS 0xFF5E0040 1
        MIO38_39 0xFF180098 2
        GPIO_DATA5 0xFF0A0054 1
    } {
        puts "REG $name [mrd -force $address $count]"
    }
    puts [targets]
    flush stdout
}

proc require_halted {} {
    global serial
    set count 0
    foreach p [targets -target-properties] {
        if {![dict exists $p jtag_cable_serial] || [dict get $p jtag_cable_serial] ne $serial} {continue}
        if {[string match {Cortex-A53 #?} [dict get $p name]]} {
            incr count
            if {[dict get $p state_reason] eq "Running"} {error "A53 is running; stop it before PS/DDR tests"}
        }
    }
    if {$count != 4} {error "Expected all four A53 cores; found $count"}
}

proc init_checked {script} {
    require_halted
    select_z19 PSU
    uplevel #0 [list source $script]
    # The generated Tcl only prints and continues after some poll timeouts.
    # Make timeout a test failure, and bound every DDR training poll to 15 s.
    proc poll {address mask expected} {
        set start [clock milliseconds]
        while {1} {
            set value [read32 $address]
            if {($value & $mask) == $expected} {return}
            if {[clock milliseconds] - $start > 15000} {
                error [format "POLL_TIMEOUT address=0x%X mask=0x%X expected=0x%X actual=0x%X" $address $mask $expected $value]
            }
            after 1
        }
    }
    proc mask_poll {address mask} {
        set start [clock milliseconds]
        while {1} {
            set value [read32 $address]
            if {$value & $mask} {return}
            if {[clock milliseconds] - $start > 15000} {
                error [format "MASK_POLL_TIMEOUT address=0x%X mask=0x%X actual=0x%X" $address $mask $value]
            }
            after 1
        }
    }
    puts "PS_INIT_BEGIN $script"
    flush stdout
    psu_init
    puts "PS_INIT_COMPLETE"
    after 1000
    psu_ps_pl_isolation_removal
    after 1000
    psu_ps_pl_reset_config
    puts "PS_PL_ISOLATION_REMOVED_AND_RESET_RELEASED"
    snapshot after_init
    set stat [read32 0xFD070004]
    set pgsr [read32 0xFD080030]
    if {($stat & 7) != 1} {error [format "DDRC not in normal mode: 0x%08X" $stat]}
    if {($pgsr & 0x80004fff) != 0x80004fff} {
        error [format "DDR PHY training completion/PLL status missing: 0x%08X" $pgsr]
    }
    # Match the training-error test in this XSA's generated psu_init.c.
    if {(($pgsr & 0x1fff0000) >> 18) != 0} {
        error [format "DDR PHY reports training errors: 0x%08X" $pgsr]
    }
    puts "PS_INITIALIZATION_PASS"
}

proc model_address_valid {address bytes} {
    # 8 GiB physical DDR: low 2 GiB + high 6 GiB; omit software's low 128 MiB.
    expr {($address >= 0x08000000 && $address + $bytes <= 0x80000000) ||
          ($address >= 0x800000000 && $address + $bytes <= 0x980000000)}
}

proc ddr_sample_test {} {
    require_halted
    select_z19 PSU
    set bases {0x08000000 0x10000000 0x20000000 0x40000000 0x7EF7BC00 0x7FFFFC00
               0x800000000 0x83FFFFC00 0x840000000 0x87FFFFC00 0x880000000
               0x8BFFFFC00 0x8C0000000 0x8F3B7BC00 0x8F3C00000 0x8FFFFFC00
               0x900000000 0x93FFFFC00 0x940000000 0x9707FFC00 0x97FFFFC00}
    # Write ALL windows before reading any; distinct values expose aliasing.
    set words 256
    foreach seed {0x00000000 0xffffffff 0xaaaaaaaa 0x55555555} {
        set index 0
        foreach base $bases {
            if {![model_address_valid $base [expr {4*$words}]]} {error "Unsafe test address $base"}
            set expected {}
            for {set i 0} {$i < $words} {incr i} {
                lappend expected [expr {($seed ^ (($index+1)*0x01010101) ^ ($i*0x00010001)) & 0xffffffff}]
            }
            set expected_by_base($base) $expected
            mwr -force $base $expected
            incr index
        }
        foreach base $bases {
            set actual [mrd -force -value $base $words]
            if {[llength $actual] != $words} {error "Short DDR read at $base"}
            for {set i 0} {$i < $words} {incr i} {
                set got [expr {wide([lindex $actual $i]) & 0xffffffff}]
                set want [lindex $expected_by_base($base) $i]
                if {$got != $want} {
                    error [format "DDR_MISMATCH address=0x%X expected=0x%08X got=0x%08X" [expr {$base+4*$i}] $want $got]
                }
            }
        }
        puts [format "DDR_PATTERN_PASS seed=0x%08X windows=%d bytes_per_window=%d" $seed [llength $bases] [expr {$words*4}]]
        flush stdout
    }
    puts "DDR_SAMPLED_READ_WRITE_AND_ALIAS_TEST_PASS"
}

proc csr_test {} {
    require_halted
    select_z19 PSU
    set base 0x500000000
    foreach {offset expected name} {0x44 77 MAGIC 0x48 16384 MAX_TOKENS 0x54 2 MEMORY_MODE} {
        set actual [read32 [expr {$base+$offset}]]
        puts "CSR $name expected=$expected actual=$actual"
        if {$actual != $expected} {error "CSR mismatch: $name"}
    }
    foreach value {0 0xffffffff 0xaaaaaaaa 0x55555555 77} {
        mwr -force [expr {$base+0x0c}] $value
        if {[read32 [expr {$base+0x0c}]] != $value} {error "CSR scratch read/write failed"}
    }
    mwr -force [expr {$base+0xc0}] 1
    after 100
    foreach offset {0x04 0x20 0x4c 0x50} {
        set value [read32 [expr {$base+$offset}]]
        puts [format "CSR_AFTER_RESET offset=0x%02X value=0x%08X" $offset $value]
        if {$value != 0} {error "CSR reset state not clear at $offset"}
    }
    if {[read32 [expr {$base+0x54}]] != 2} {error "CSR mode changed after soft reset"}
    puts "CSR_IDENTIFICATION_RW_AND_RESET_PASS"
}

proc cpu_test {elf} {
    require_halted
    select_z19 "Cortex-A53 #0"
    rst -processor -clear-registers -isa A64
    puts "CPU_AFTER_RESET [state]"
    mwr -force 0xffff0000 0 16
    dow $elf
    con
    select_z19 PSU
    set code [catch {
        set start [clock milliseconds]
        while {1} {
            set state [read32 0xffff0004]
            if {$state == 2 || ($state & 0xfff00000) == 0xbad00000} {break}
            if {[clock milliseconds] - $start > 30000} {error "A53 smoke test timed out"}
            after 100
        }
        puts "A53_RESULT [mrd -force 0xffff0000 16]"
        if {[read32 0xffff0000] != 0x5a193201 || $state != 2} {error "A53 smoke test failed"}
        if {[read32 0xffff000c] != 86016} {error "A53 DDR word count incomplete"}
        puts "A53_CPU_DDR_CSR_SMOKE_PASS windows=21 bytes_per_window=4096 patterns=4 verified_words=86016"
    } message options]
    select_z19 "Cortex-A53 #0"
    if {[state] eq "Running"} {stop}
    puts "A53_FINAL_STATE [state]"
    if {$code} {return -options $options $message}
}

