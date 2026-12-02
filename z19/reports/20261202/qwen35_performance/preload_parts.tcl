# Append to the qualified preload script after its board, DDR and source checks.
set chunk_bytes [expr {4 << 20}]
set piece_bytes [expr {256 << 10}]
set readbacks physical_readbacks
file mkdir $readbacks
set verified [dict create]
foreach path [glob -nocomplain preload_interrupted*.log] {
    set log [open $path r]
    while {[gets $log line] >= 0} {
        if {[regexp {^WEIGHT_VERIFIED core=(\d+) offset=(\d+) bytes=(\d+) sha256=([0-9a-f]{64})$} $line -> c off n digest]} {
            dict set verified $c,$off $digest
        }
    }
    close $log
}
proc binary_out {path bytes} {
    set out [open $path wb]
    puts -nonewline $out $bytes
    close $out
}
proc dap_bytes {address size} {
    mrd -force -bin -file part_read.bin $address [expr {$size/4}]
    if {[file size part_read.bin] != $size} {error "Short DAP read at $address"}
    set input [open part_read.bin rb]
    set data [read $input]
    close $input
    return $data
}
proc snapshot_name {core offset} {
    return [file join $::readbacks [format "core%d_%09d.bin" $core $offset]]
}
# Finish the unwritten tail first. Then collect the material from earlier,
# completely compared chunks. Save only independent physical reads.
foreach known {0 1} {
    for {set core 0} {$core < 2} {incr core} {
        set base [lindex {0x20000000 0x40000000} $core]
        set shard [open [file join $model core${core}.int4.bin] rb]
        for {set offset 0} {$offset < $shard_bytes} {incr offset $chunk_bytes} {
            set path [snapshot_name $core $offset]
            set prior [dict exists $verified $core,$offset]
            if {$prior != $known} {continue}
            set n [expr {min($chunk_bytes,$shard_bytes-$offset)}]
            seek $shard $offset
            set data [read $shard $n]
            if {[string length $data] != $n} {error "Short host read"}
            binary_out chunk_source.bin $data
            set expected [sha chunk_source.bin]
            if {$prior && [dict get $verified $core,$offset] ne $expected} {error "Previous source SHA differs"}
            set address [expr {$base+$offset}]
            set check [expr {min(64,$n)}]
            set retain 0
            if {[file isfile $path] && [file size $path] == $n && [sha $path] eq $expected} {
                set retain [expr {[dap_bytes $address $check] eq [string range $data 0 [expr {$check-1}]] &&
                            [dap_bytes [expr {$address+$n-$check}] $check] eq [string range $data end-[expr {$check-1}] end]}]
                if {!$retain} {puts "ANCHOR_CHANGED core=$core offset=$offset"}
            }
            if {!$retain} {
                set capture [open ${path}.partial wb]
                try {
                    for {set i 0} {$i < $n} {incr i $piece_bytes} {
                        set block [string range $data $i [expr {min($n,$i+$piece_bytes)-1}]]
                        set pos [expr {$address+$i}]
                        set size [string length $block]
                        puts [format "DAP_PIECE core=%d offset=%d address=%08x bytes=%d reread=%d" $core [expr {$offset+$i}] $pos $size $prior]
                        flush stdout
                        set back {}
                        if {$prior} {
                            set back [dap_bytes $pos $size]
                            if {$back ne $block} {puts [format "PRIOR_READ_DIFFERED address=%08x" $pos]}
                        }
                        for {set trial 0} {$back ne $block && $trial < 2} {incr trial} {
                            binary_out part_write.bin $block
                            mwr -force -bypass-cache-sync -bin -file part_write.bin $pos [expr {$size/4}]
                            set back [dap_bytes $pos $size]
                        }
                        if {$back ne $block} {error [format "Readback mismatch at %08x" $pos]}
                        puts -nonewline $capture $back
                    }
                } finally {
                    close $capture
                }
                if {[sha ${path}.partial] ne $expected} {error "Physical snapshot SHA mismatch"}
                file rename -force ${path}.partial $path
            }
            puts [format "WEIGHT_VERIFIED core=%d offset=%d bytes=%d sha256=%s" $core $offset $n $expected]
            flush stdout
        }
        close $shard
    }
}
for {set core 0} {$core < 2} {incr core} {
    set ordered {}
    for {set offset 0} {$offset < $shard_bytes} {incr offset $chunk_bytes} {
        lappend ordered [snapshot_name $core $offset]
    }
    set physical [lindex [exec cat {*}$ordered | sha256sum] 0]
    if {$physical ne [lindex $hashes $core]} {error "Complete physical shard SHA mismatch on core $core"}
    puts "PHYSICAL_SHARD_SHA core=$core bytes=$shard_bytes chunks=[llength $ordered] sha256=$physical"
}
puts "MIT_16K_PRELOAD_VERIFIED bytes=[expr {2*$shard_bytes}]"
disconnect
