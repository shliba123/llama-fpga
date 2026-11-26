cd /opt/ssd/llama-fpga-z19-qwen35-int4-20261105/hardware_int4_001
source ./cold_helpers_001.tcl
connect -url tcp:127.0.0.1:3122
select_z19 PSU
if {[read32 0xff5e0200] != 0x100} {error "Expected reset into volatile JTAG boot"}
for {set i 0} {$i < 4} {incr i} {
 select_z19 "Cortex-A53 #$i"
 if {[string match {Running*} [state]]} {stop}
}
require_halted
set bit ../platform_ingress_diag_007/full_008/qwen35_ingress_diag_008.bit
if {[lindex [exec sha256sum $bit] 0] ne "2708a349bbd45eaaf65420ac222da9599abd550722fe4ccfbb01dbeaff854413"} {error "Bitstream hash mismatch"}
foreach p [targets -target-properties] {
 if {[dict exists $p jtag_cable_serial] && [dict get $p jtag_cable_serial] eq "210512180081" && [dict get $p name] eq "PL"} {jtag targets [dict get $p jtag_device_id]}
}
puts "PROGRAM_FREQUENCY [jtag frequency 30000000]"
after 1000
select_z19 {PS TAP}
fpga -file $bit
puts "CONFIG_STATUS [fpga -config-status]"
puts "TEST_FREQUENCY [jtag frequency 1000000]"
after 1000
set initfile /home/monkey/qwen35_z19_nov20/nov22_native64_address_phase_001/profiles/control/config.tcl
if {[lindex [exec sha256sum $initfile] 0] ne "e68322d9e6b43998bd7e4a97671c777381a97f53b85e5f57fc6c0fd9c9c91d78"} {error "Init hash mismatch"}
init_checked $initfile
select_z19 PSU
if {!([read32 0xfd070000]&0x400)} {error "Controller 2T disabled"}
puts "GENERATED_PHY_DCR [mrd -force 0xfd080100]"
select_z19 PSU
if {([read32 0xfd1a0080]&0x3f07)!=0x400} {error "Expected DDR600 divider"}
select_z19 PSU
if {[read32 0xff5e00c0] != 0x01010502} {error "Unexpected PL clock"}
if {[read32 0x500000004] != 0x51333503} {error "INT4 DMA identity mismatch"}
if {([read32 0x500000000] & 9) != 8} {error "Engine not idle and ready"}
if {([read32 0xfd070000]&0x3000)!=0} {error "Expected native full 64-bit bus"}
puts [format "NATIVE64_MSTR %08x" [read32 0xfd070000]]
if {([read32 0xfd070000]&0x3000)!=0} {error "Native x64 required"}
set observed [read32 0xfd070208]
puts [format "NATIVE64_REG 0xfd070208 %08x" $observed]
if {$observed != 0x1010100} {error "Active native profile differs at 0xfd070208"}
set observed [read32 0xfd07020c]
puts [format "NATIVE64_REG 0xfd07020c %08x" $observed]
if {$observed != 0x1010101} {error "Active native profile differs at 0xfd07020c"}
set observed [read32 0xfd080558]
puts [format "NATIVE64_REG 0xfd080558 %08x" $observed]
if {$observed != 0x0} {error "Active native profile differs at 0xfd080558"}
set observed [read32 0xfd08055c]
puts [format "NATIVE64_REG 0xfd08055c %08x" $observed]
if {$observed != 0x0} {error "Active native profile differs at 0xfd08055c"}
set observed [read32 0xfd080560]
puts [format "NATIVE64_REG 0xfd080560 %08x" $observed]
if {$observed != 0x0} {error "Active native profile differs at 0xfd080560"}
puts NATIVE64_PROFILE_VERIFIED\ e68322d9e6b43998bd7e4a97671c777381a97f53b85e5f57fc6c0fd9c9c91d78
proc x16_sample_test {} {
    require_halted
    select_z19 PSU
    set bases {0x20000000 0x24000000 0x28000000 0x2f000000 0x40000000 0x44000000 0x48000000 0x4f000000}
    # Write ALL windows before reading any; distinct values expose aliasing.
    set words 256
    foreach seed {0x00000000 0xffffffff 0xaaaaaaaa 0x55555555} {
        set index 0
        foreach base $bases {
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
x16_sample_test
set f [open boot_mode_before_reset.txt r]; set original [string trim [read $f]]; close $f
if {$original != 5} {error "Saved boot mismatch"}
mwr -force 0xff5e0200 $original
if {[read32 0xff5e0200] != $original} {error "Boot restore failed"}
for {set i 0} {$i < 4} {incr i} {
 select_z19 "Cortex-A53 #$i"
 rst -processor -clear-registers -isa A64
 if {![string match {Stopped:*} [state]]} {error "CPU not halted"}
}
puts QWEN35_INT4_COLD_INIT_DDR_PASS
disconnect
exit
