# Run with the replacement board's qualified x64 PS initialization and all engines idle.
source /opt/ssd/llama-fpga-z19-qwen35-int4-20261105/hardware_int4_001/cold_helpers_001.tcl
set model /home/monkey/qwen35_z19_nov20/nov24_astra_001/bundle/weights
set shard_bytes 236083200
set hashes {41af84df33678a2d84cd1a0f568d15d34e63c65d5fe597fcc1652e55b5bedea2 39861d84b0d9129f7023465d06edf59a9cf0a0076dffaa557bac70c04a3c41cc}
proc sha {file} {return [lindex [exec sha256sum $file] 0]}
for {set core 0} {$core<2} {incr core} {
    set shard [file join $model core${core}.int4.bin]
    if {[file size $shard]!=$shard_bytes || [sha $shard] ne [lindex $hashes $core]} {error "Shard $core mismatch"}
}
connect -url tcp:127.0.0.1:3122
after 300
set devices {}
foreach props [targets -target-properties] {
    if {[dict exists $props jtag_cable_serial] && [dict get $props jtag_cable_serial] eq $serial &&
        [dict get $props name] eq "PL" && [dict get $props jtag_device_name] eq "xczu19"} {
        lappend devices [dict get $props jtag_device_id]
    }
}
if {[llength $devices]!=1} {error "Expected the replacement Z19"}
jtag targets [lindex $devices 0]
puts "JTAG_HZ [jtag frequency 15000000]"
select_z19 PSU
foreach {address expected} {0xffcc100c 0x44c121c5 0xffcc1010 0x013a5543 0xffcc1014 0x40000000
                            0xfd070000 0x81040410 0xff5e00c0 0x01010502 0x500000004 0x51333503} {
    if {[read32 $address]!=$expected} {error "Unexpected board register $address"}
}
if {([read32 0xfd070004]&7)!=1 || ([read32 0x500000000]&13)!=8} {error "Board not idle"}
for {set core 0} {$core<4} {incr core} {
    select_z19 "Cortex-A53 #$core"
    if {![string match {Stopped:*} [state]]} {error "Expected A53 #$core halted after cold initialization"}
}
select_z19 PSU
mwr -force -bypass-cache-sync 0xff5e0230 [expr {[read32 0xff5e0230]|8}]
if {!([read32 0xff5e0230]&8)} {error "GEM3 reset failed"}
# Each location is beyond the end of its weight shard. Check both halves of each 512 MiB bank.
set scratch {0x2f000100 0x3f000100 0x4f000100 0x5f000100}
set saved {}
set markers {}
foreach address $scratch {
    dict set saved $address [read32 $address]
    dict set markers $address [expr {(0x6135a7c3 ^ ($address>>12)) & 0xffffffff}]
}
try {
    dict for {addr value} $markers {mwr -force -bypass-cache-sync $addr $value}
    dict for {addr value} $markers {
        if {[read32 $addr]!=$value} {error "Extended DDR window alias at $addr"}
    }
} finally {
    dict for {addr value} $saved {mwr -force -bypass-cache-sync $addr $value}
}
puts "EXTENDED_PHYSICAL_WINDOWS_PASS"

set chunk_bytes [expr {4<<20}]
for {set core 0} {$core<2} {incr core} {
    set base [lindex {0x20000000 0x40000000} $core]
    set shard [open [file join $model core${core}.int4.bin] rb]
    fconfigure $shard -translation binary
    set chunks 0
    for {set offset 0} {$offset<$shard_bytes} {incr offset $chunk_bytes} {
        set n [expr {min($chunk_bytes,$shard_bytes-$offset)}]
        set data [read $shard $n]
        if {[string length $data]!=$n} {error "Short host read"}
        set temp [open write_chunk.bin wb]
        puts -nonewline $temp $data
        close $temp
        set expected [sha write_chunk.bin]
        set addr [expr {$base+$offset}]
        set good 0
        for {set attempt 1} {$attempt<=2 && !$good} {incr attempt} {
            mwr -force -bypass-cache-sync -bin -file write_chunk.bin $addr [expr {$n/4}]
            mrd -force -bin -file read_chunk.bin $addr [expr {$n/4}]
            set good [expr {[file size read_chunk.bin]==$n && [sha read_chunk.bin] eq $expected}]
        }
        if {!$good} {error [format "MIT shard %d readback failed at %08x" $core $addr]}
        incr chunks
        puts [format "WEIGHT_VERIFIED core=%d offset=%d bytes=%d sha256=%s" $core $offset $n $expected]
        flush stdout
    }
    close $shard
    puts "SHARD_VERIFIED core=$core bytes=$shard_bytes chunks=$chunks sha256=[lindex $hashes $core]"
}
puts "MIT_16K_PRELOAD_VERIFIED bytes=[expr {2*$shard_bytes}]"
disconnect
