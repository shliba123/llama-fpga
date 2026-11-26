source /opt/ssd/llama-fpga-z19-qwen35-int4-20261105/hardware_int4_001/cold_helpers_001.tcl
connect -url tcp:127.0.0.1:3122
after 400
select_z19 PSU
foreach {name address expected} {DNA0 0xffcc100c 0x44c121c5 DNA1 0xffcc1010 0x013a5543 DNA2 0xffcc1014 0x40000000} {
    set word [read32 $address]
    if {$word != $expected} {error "Unexpected board $name"}
    puts [format "%s %08x" $name $word]
}
foreach {name address} {boot 0xff5e0200 mstr 0xfd070000 stat 0xfd070004 clk 0xff5e00c0 gpio 0xff0a0054} {
    set reg($name) [read32 $address]
    puts [format "%s %08x" $name $reg($name)]
}
select_z19 {PS TAP}
puts [fpga -config-status]
if {$reg(mstr)==0x81040410 && ($reg(stat)&7)==1 && $reg(clk)==0x01010502 && ($reg(gpio)&0x80000000)} {
    select_z19 PSU
    foreach {label address} {id 0x500000004 flags 0x500000000 mailbox 0xffff8000 seq 0xffff8008 ack 0xffff8010} {
        puts [format "%s %08x" $label [read32 $address]]
    }
}
disconnect
