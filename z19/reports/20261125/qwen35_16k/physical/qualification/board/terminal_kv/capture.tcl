source /opt/ssd/llama-fpga-z19-qwen35-int4-20261105/hardware_int4_001/cold_helpers_001.tcl
connect -url tcp:127.0.0.1:3122
after 350
select_z19 PSU
if {[read32 0x500000004]!=0x51333563 || ([read32 0x500000000]&5)} {error "Expected idle 16K image"}
set pos [read32 0xfffcc96c]
puts "FINAL_POSITION $pos"
if {$pos!=16383} {error "Firmware did not reach the terminal position"}
mrd -force -bin -file l3_c0_key_p0.bin 0x2e3ac000 256
mrd -force -bin -file l3_c0_key_p1024.bin 0x2e4ac000 256
mrd -force -bin -file l3_c0_key_p16383.bin 0x2f3abc00 256
mrd -force -bin -file l3_c0_value_p0.bin 0x2f3ac000 256
mrd -force -bin -file l3_c0_value_p1024.bin 0x2f4ac000 256
mrd -force -bin -file l3_c0_value_p16383.bin 0x303abc00 256
mrd -force -bin -file l3_c1_key_p0.bin 0x4e3ac000 256
mrd -force -bin -file l3_c1_key_p1024.bin 0x4e4ac000 256
mrd -force -bin -file l3_c1_key_p16383.bin 0x4f3abc00 256
mrd -force -bin -file l3_c1_value_p0.bin 0x4f3ac000 256
mrd -force -bin -file l3_c1_value_p1024.bin 0x4f4ac000 256
mrd -force -bin -file l3_c1_value_p16383.bin 0x503abc00 256
mrd -force -bin -file l23_c0_key_p0.bin 0x38c1c000 256
mrd -force -bin -file l23_c0_key_p1024.bin 0x38d1c000 256
mrd -force -bin -file l23_c0_key_p16383.bin 0x39c1bc00 256
mrd -force -bin -file l23_c0_value_p0.bin 0x39c1c000 256
mrd -force -bin -file l23_c0_value_p1024.bin 0x39d1c000 256
mrd -force -bin -file l23_c0_value_p16383.bin 0x3ac1bc00 256
mrd -force -bin -file l23_c1_key_p0.bin 0x58c1c000 256
mrd -force -bin -file l23_c1_key_p1024.bin 0x58d1c000 256
mrd -force -bin -file l23_c1_key_p16383.bin 0x59c1bc00 256
mrd -force -bin -file l23_c1_value_p0.bin 0x59c1c000 256
mrd -force -bin -file l23_c1_value_p1024.bin 0x59d1c000 256
mrd -force -bin -file l23_c1_value_p16383.bin 0x5ac1bc00 256
puts "TERMINAL_CACHE_CAPTURED"
disconnect
