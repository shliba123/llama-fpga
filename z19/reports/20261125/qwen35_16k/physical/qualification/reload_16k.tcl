# Volatile PL-only transition to Qwen3.5, preserving initialized PS DDR.
# Leaves all A53 halted; start the dedicated new loader separately.
# Call only after the matching build's timing, DRC, XSA and hashes were checked.
# argv: BIT EXPECTED_SHA256. No psu_init, DDR writes, or processor reset.
set ::inference_library_only 1
source /opt/ssd/llama-fpga-z19-qwen35-int4-20261105/runner_source_019_jtag_mailbox/bringup/inference_jtag.tcl

proc require_loader_idle {} {
    global ctrl
    select_z19 PSU
    foreach {reg val} {0xffcc100c 0x44c121c5 0xffcc1010 0x013a5543 0xffcc1014 0x40000000 0xfd070000 0x81040410} {
        if {[read32 $reg]!=$val} {error "Unexpected replacement board or DDR configuration"}
    }
    if {(([read32 0xfd070000]>>12)&3)!=0} {error "Full-width native DDR required"}
    if {([read32 0xfd070004] & 7) != 1} {error "PS DDR is not in normal mode"}
    if {([read32 0xff5e00c0] & 0x013f3f07) != 0x01010502} {error "PL0 clock divider differs from generated Qwen platform"}
    foreach address {0xff0a0344 0xff0a0348 0xff0a0054} {
        if {([read32 $address] & 0x80000000) == 0} {error "PS PL0 GPIO reset is not configured/released"}
    }
    if {[read32 [expr {$ctrl+4}]] != 0x51333503} {error "Expected baseline INT4 image"}
    if {([read32 $ctrl] & 9) != 8} {error "Engine busy"}
    select_z19 "Cortex-A53 #0"
    if {![string match {Stopped:*} [state]]} {error "Checker must be halted"}
    select_z19 PSU
}

proc reload_main {} {
    global argc argv serial ctrl
    if {$argc != 2} {error "reload_pl.tcl BIT EXPECTED_SHA256"}
    lassign $argv bit expected
    set bit [file normalize $bit]
    if {![file isfile $bit] || ![regexp {^[0-9a-f]{64}$} $expected]} {
        error "Missing bitstream or invalid expected digest"
    }
    set digest [lindex [exec sha256sum $bit] 0]
    if {$digest ne $expected} {error "Bitstream digest mismatch"}
    connect -url tcp:127.0.0.1:3122
    after 1000
    set found {}
    foreach p [targets -target-properties] {
        if {[dict exists $p jtag_cable_serial] && [dict get $p jtag_cable_serial] eq $serial &&
            [dict get $p name] eq "PL" && [dict get $p jtag_device_name] eq "xczu19"} {
            lappend found [dict get $p jtag_device_id]
        }
    }
    if {[llength $found] != 1} {error "Expected the authorized Z19 only"}
    jtag targets [lindex $found 0]
    puts "JTAG_FREQUENCY [jtag frequency 30000000]"
    require_loader_idle
    for {set core 1} {$core < 4} {incr core} {
        select_z19 "Cortex-A53 #$core"
        if {![string match {Stopped:*} [state]]} {error "A53 core $core must already be stopped"}
    }
    select_z19 "Cortex-A53 #0"
    set cpu_state [state]
    if {[string match {Running*} $cpu_state]} {
        stop
    } elseif {![string match {Stopped:*} $cpu_state]} {
        error "A53 loader must be running or already halted with validated idle image"
    }
    puts "A53_LOADER_QUIESCED previous_state=$cpu_state"
    # On failure leave A53 halted, so it cannot access an unverified PL image.
    select_z19 PSU
    if {[read32 0xfd0703fc]!=0 || ([read32 0xfd070308]&0x36000000)!=0x36000000} {error "DDR not drained"}
    set saved {}
    foreach address {0xfd070000 0xfd070004 0xfd080030 0xff5e00c0
                     0xff0a0054 0xff0a0344 0xff0a0348 0xfd360004 0xfd370004 0xfd380004 0xfd390004 0xfd3a0004 0xfd3b0004} {
        dict set saved $address [read32 $address]
    }
    # XSCT fpga targets the root programmable TAP, not the PL child.
    # select_z19 additionally pins the exact physical cable serial.
    select_z19 {PS TAP}
    puts "PL_RELOAD_BEGIN $bit SHA256=$digest"
    flush stdout
    fpga -file $bit
    puts "FPGA_CONFIG_STATE [fpga -state]"
    set configuration [fpga -config-status]
    puts $configuration
    if {![regexp {CONFIG STATUS:\s+([0-9]+)} $configuration -> value]} {
        error "Unrecognized FPGA configuration status"
    }
    if {($value & 0x28038001) != 0 || ($value & 0x6010) != 0x6010} {
        error "FPGA startup, DONE, CRC, identity, or temperature check failed"
    }
    select_z19 PSU
    # Exact PL0 reset GPIO from generated psu_ps_pl_reset_config_data.
    # Pulse only bit31; DDR controller and PS clocks remain untouched.
    set gpio [read32 0xff0a0054]
    mwr -force 0xff0a0054 [expr {$gpio & 0x7fffffff}]
    after 10
    if {[read32 0xff0a0054] & 0x80000000} {error "PL reset assertion failed"}
    mwr -force 0xff0a0054 $gpio
    after 10
    if {([read32 0xff0a0054] & 0x80000000) == 0} {error "PL reset release failed"}
    puts "QWEN35_PL_RESET_PULSED_PS_DDR_UNCHANGED"
    dict for {address expected_value} $saved {
        set actual [read32 $address]
        if {$actual != $expected_value} {error "PS state changed at $address: $actual"}
        puts [format "PS_REGISTER_PRESERVED %09x %08x" $address $actual]
    }
    after 100
    if {[read32 [expr {$ctrl+4}]] != 0x51333563} {error "New Qwen3.5 INT4 parameter-DMA image identity mismatch"}
    if {([read32 $ctrl] & 15) != 8} {error "New image failed to leave reset/enter idle"}
    mrd -force -bin -file retention.bin 0x2ac13800 286720
    if {[file size retention.bin]!=1146880 || [lindex [exec sha256sum retention.bin] 0] ne "61647774ea18bd59e6cc11847e43a7833c78a9a68967ca49eb9a9956f1acaeb6"} {error "Post-reload weight mismatch at 0x2ac13800"}
    puts "RETAINED_EDIT 0x2ac13800 1146880 61647774ea18bd59e6cc11847e43a7833c78a9a68967ca49eb9a9956f1acaeb6"
    mrd -force -bin -file retention.bin 0x4ac13800 286720
    if {[file size retention.bin]!=1146880 || [lindex [exec sha256sum retention.bin] 0] ne "6db40484391a32a1861b65c212eeae8cf5170cbe270c9585f5f4a3c523224c3b"} {error "Post-reload weight mismatch at 0x4ac13800"}
    puts "RETAINED_EDIT 0x4ac13800 1146880 6db40484391a32a1861b65c212eeae8cf5170cbe270c9585f5f4a3c523224c3b"
    mrd -force -bin -file retention.bin 0x2c4f8400 286720
    if {[file size retention.bin]!=1146880 || [lindex [exec sha256sum retention.bin] 0] ne "b280cc4ca4b6893547370c963f33f6cc906abcacb5889fc813ae8a8f31bf27bd"} {error "Post-reload weight mismatch at 0x2c4f8400"}
    puts "RETAINED_EDIT 0x2c4f8400 1146880 b280cc4ca4b6893547370c963f33f6cc906abcacb5889fc813ae8a8f31bf27bd"
    mrd -force -bin -file retention.bin 0x4c4f8400 286720
    if {[file size retention.bin]!=1146880 || [lindex [exec sha256sum retention.bin] 0] ne "d62d82039d863a27972a9174503594f9bd31dd777f813be66fde94e719cd90d5"} {error "Post-reload weight mismatch at 0x4c4f8400"}
    puts "RETAINED_EDIT 0x4c4f8400 1146880 d62d82039d863a27972a9174503594f9bd31dd777f813be66fde94e719cd90d5"
    puts "QWEN35_PL_RELOAD_PASS_ALL_A53_HALTED SHA256=$digest"
    disconnect
}

if {[catch {reload_main} message options]} {
    puts stderr "Z19_PL_RELOAD_FAIL: $message"
    puts stderr [dict get $options -errorinfo]
    catch {disconnect}
    exit 1
}
exit 0
