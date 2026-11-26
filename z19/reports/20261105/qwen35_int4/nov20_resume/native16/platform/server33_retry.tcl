source /opt/ssd/llama-fpga-z19-qwen35-int4-20261105/hardware_int4_001/cold_helpers_001.tcl
set root /opt/ssd/llama-fpga-z19-qwen35-int4-20261105
set out /home/monkey/qwen35_z19_nov20/model_native16/server33_out
file mkdir $out
connect -url tcp:127.0.0.1:3122
select_z19 PSU
if {[read32 0x500000004]!=0x51333533 || [read32 0x500000000]&1} {error "Wrong or busy image"}
if {([read32 0xfd070004]&7)!=1} {error "DDR not normal"}
for {set c 0} {$c<4} {incr c} {
 select_z19 "Cortex-A53 #$c"
 catch {stop};after 250
 if {![string match {Stopped:*} [state]]} {error "CPU halt failed"}
}
select_z19 PSU
# Stop the previous network loader DMA before starting no-GEM isolation.
mwr -force -bypass-cache-sync 0xff5e0230 [expr {[read32 0xff5e0230] | 8}]
after 20
if { !([read32 0xff5e0230]&8) } {error "GEM3 reset not asserted"}
puts GEM3_HELD_IN_RESET
select_z19 "Cortex-A53 #0"
rst -processor -clear-registers -isa A64
if {[lindex [exec sha256sum /home/monkey/qwen35_z19_nov20/model_native16/runner_030/network_loader.elf] 0] ne "274f773bd760b6019c0b2e4e36ed8ab68a083bd7f2511917df69004aaf8f1fbd"} {error "ELF hash mismatch"}
select_z19 PSU
mwr -force -bypass-cache-sync 0xffff8000 [list 0 0]
select_z19 "Cortex-A53 #0"
dow /home/monkey/qwen35_z19_nov20/model_native16/runner_030/network_loader.elf
con
select_z19 PSU
set start [clock milliseconds]
while {[read32 0xffff8000]!=0x47303031 || [read32 0xffff8004]!=0x514a5441} {
 if {[clock milliseconds]-$start>60000} {error "Fresh mailbox did not initialize"}
 after 100
}
puts "FRESH_MAILBOX_READY_MS [expr {[clock milliseconds]-$start}]"
set devices {}
foreach p [targets -target-properties] {
 if {[dict exists $p jtag_cable_serial] && [dict get $p jtag_cable_serial] eq "210512180081" && [dict get $p name] eq "PL"} {lappend devices [dict get $p jtag_device_id]}
}
if {[llength $devices]!=1} {error "Exact Z19 JTAG device not found"}
jtag targets [lindex $devices 0]
puts "JTAG_FREQ [jtag frequency 15000000]"
set seq 0
proc u64 {addr} {return [expr {[read32 $addr] | ([read32 [expr {$addr+4}]]<<32)}]}
proc ddr_quiescent {} {
 set begin [clock milliseconds]
 while {1} {
  set ports [read32 0xfd0703fc]
  set cam [read32 0xfd070308]
  if {$ports==0 && ($cam&0x36000000)==0x36000000} {return}
  if {[clock milliseconds]-$begin>2000} {error "DDR not quiescent before upload CRC"}
  after 1
 }
}
proc command {op addr length} {
 global seq
 incr seq
 mwr -force -bypass-cache-sync 0xffff8030 [list $op 0 [expr {$addr&0xffffffff}] [expr {($addr>>32)&0xffffffff}] $length 0]
 mwr -force -bypass-cache-sync 0xffff8008 $seq
 set start [clock milliseconds]
 while {[read32 0xffff8010]!=$seq} {
  if {[clock milliseconds]-$start>120000} {error "Mailbox command timeout op=$op"}
  after 1
 }
 return [list [read32 0xffff8018] [read32 0xffff8020] [u64 0xffff8028]]
}
proc exact {sock n} {
 set b [read $sock $n]
 if {[string length $b]!=$n} {error "Client closed or short request"}
 return $b
}
proc serve {sock ip port} {
 global out
 fconfigure $sock -translation binary -encoding binary -buffering none -blocking 1
 puts "CLIENT $ip:$port"
 try {
  while {1} {
   set header [read $sock 24]
   if {[string length $header]==0 && [eof $sock]} {break}
   if {[string length $header]!=24} {error "Short header"}
   binary scan $header iiiiw magic op clientseq len addr
   if {($magic&0xffffffff)!=0x5a194e51 || $len<0} {error "Invalid header"}
   if {$op ni {0 3 4 8 9 10 11}} {error "Preloaded lane48 runner command unsupported"}
   if {$op==8 || $op==9} {
    if {$len<=0 || $len>1048576 || ($op!=1 && $len>65536)} {error "Bad payload length"}
    set data [exact $sock $len]
    if {$op==1} {
     if {$addr<0x800000000 || $addr+$len>0x900000000 || ($addr&3) || ($len&3)} {error "Invalid upload address"}
     if {[read32 0x500000000]&1 || ([lindex [command 10 0 0] 1]&1)} {error "Busy runner"}
     set destination $addr
    } else {set destination 0xfffe0000}
    set f [open $out/request_payload.bin wb];fconfigure $f -translation binary;puts -nonewline $f $data;close $f
    mwr -force -bypass-cache-sync -bin -file $out/request_payload.bin $destination [expr {($len+3)/4}]
    if {$op==1} {ddr_quiescent}
   }
   lassign [command $op $addr $len] status value count
   puts -nonewline $sock [binary format iiiiw 0x5a194e52 $status $clientseq $value $count]
   flush $sock
   if {$op==10 && $addr==0 && !$status && ($value&4) && ![file exists $out/first_runner_error.txt]} {
    set f [open $out/first_runner_error.txt {WRONLY CREAT EXCL}]
    try {
     puts $f [format "runner_flags %08x count %d" $value $count]
     foreach {name address} {phase 0x00000000fffcc958 position 0x00000000fffcc96c layer 0x00000000fffcc968 error 0x00000000fffcc978 active 0x00000000fffd4f40 status 0x500000000 core0 0x500000030 core1 0x500000034 summary 0x500000038 interface 0x50000003c} {
      puts $f [format "%s %08x" $name [read32 $address]]
      flush $f
     }
    } finally {close $f}
   }
  }
 } on error {msg opts} {puts "CLIENT_ERROR $msg";puts [dict get $opts -errorinfo]} finally {catch {close $sock}}
 puts CLIENT_CLOSED
}
set listener [socket -server serve -myaddr 127.0.0.1 19019]
puts "JTAG_MAILBOX_SERVER_READY localhost:19019"
flush stdout
vwait forever
