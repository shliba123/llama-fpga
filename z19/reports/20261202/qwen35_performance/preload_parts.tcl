# Appended to the qualified preload.tcl after its board, DDR and shard checks.
# Re-read the bytes for every previously verified chunk. New chunks are written
# in smaller DAP transfers so that the last completed address is visible.
set chunk_bytes [expr {4 << 20}]
set piece_bytes [expr {512 << 10}]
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
proc matches_dap {address data} {
    set size [string length $data]
    mrd -force -bin -file part_read.bin $address [expr {$size/4}]
    if {[file size part_read.bin] != $size} {return 0}
    set input [open part_read.bin rb]
    set back [read $input]
    close $input
    return [expr {$data eq $back}]
}
for {set core 0} {$core<2} {incr core} {
    set base [lindex {0x20000000 0x40000000} $core]
    set shard [open [file join $model core${core}.int4.bin] rb]
    set chunks 0
    for {set offset 0} {$offset<$shard_bytes} {incr offset $chunk_bytes} {
        set n [expr {min($chunk_bytes,$shard_bytes-$offset)}]
        set data [read $shard $n]
        if {[string length $data]!=$n} {error "Short host read"}
        binary_out chunk_source.bin $data
        set expected [sha chunk_source.bin]
        set prior [dict exists $verified $core,$offset]
        if {$prior && [dict get $verified $core,$offset] ne $expected} {error "Previous source SHA differs"}
        for {set i 0} {$i<$n} {incr i $piece_bytes} {
            set block [string range $data $i [expr {min($n,$i+$piece_bytes)-1}]]
            set address [expr {$base+$offset+$i}]
            puts [format "DAP_PIECE core=%d offset=%d address=%08x bytes=%d reread=%d" $core [expr {$offset+$i}] $address [string length $block] $prior]
            flush stdout
            if {$prior && [matches_dap $address $block]} {continue}
            binary_out part_write.bin $block
            set good 0
            for {set trial 0} {$trial < 2 && !$good} {incr trial} {
                mwr -force -bypass-cache-sync -bin -file part_write.bin $address [expr {[string length $block]/4}]
                set good [matches_dap $address $block]
            }
            if {!$good} {error [format "Readback mismatch at %08x" $address]}
        }
        incr chunks
        puts [format "WEIGHT_VERIFIED core=%d offset=%d bytes=%d sha256=%s" $core $offset $n $expected]
        flush stdout
    }
    close $shard
    puts "SHARD_VERIFIED core=$core bytes=$shard_bytes chunks=$chunks sha256=[lindex $hashes $core]"
}
puts "MIT_16K_PRELOAD_VERIFIED bytes=[expr {2*$shard_bytes}]"
disconnect
