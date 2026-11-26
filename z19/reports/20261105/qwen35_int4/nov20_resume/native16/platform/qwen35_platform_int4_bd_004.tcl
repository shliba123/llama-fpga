# Qwen3.5-0.8B W4A16 dual-row engine platform. No PL DDR/MIG.
create_bd_design qwen35bd
create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.5 zynq_ultra_ps_e_0
set ::z19_dual_hpc 1
source ../board/ps_only.tcl
configure_z19_board
set ps_cell [get_bd_cells zynq_ultra_ps_e_0]
set_property -dict [list CONFIG.PSU__DDRC__SPEED_BIN {DDR4_1600K} CONFIG.PSU__CRF_APB__DDR_CTRL__FREQMHZ {600} CONFIG.PSU__DDRC__CL {10} CONFIG.PSU__DDRC__CWL {9} CONFIG.PSU__DDRC__ENABLE_2T_TIMING {1} CONFIG.PSU__DDRC__BUS_WIDTH {16 Bit}] $ps_cell
# Same GEM3/MIO wiring as the validated network loader platform.
set_property -dict [list CONFIG.PSU__ENET3__PERIPHERAL__ENABLE {1} \
 CONFIG.PSU__ENET3__PERIPHERAL__IO {MIO 64 .. 75} \
 CONFIG.PSU__ENET3__GRP_MDIO__ENABLE {1} \
 CONFIG.PSU__ENET3__GRP_MDIO__IO {MIO 76 .. 77}] [get_bd_cells zynq_ultra_ps_e_0]
create_bd_cell -type module -reference QwenPlatform compute
set_property -dict [list CONFIG.INT4 1 CONFIG.HOST_DMA 1] [get_bd_cells compute]
create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 system_rst
set_property -dict [list CONFIG.C_AUX_RESET_HIGH 1 CONFIG.C_EXT_RESET_HIGH 0] [get_bd_cells system_rst]
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 zero
set_property CONFIG.CONST_VAL 0 [get_bd_cells zero]
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 one
set_property CONFIG.CONST_VAL 1 [get_bd_cells one]
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_resetn0] [get_bd_pins system_rst/ext_reset_in]
connect_bd_net [get_bd_pins zero/dout] [get_bd_pins system_rst/aux_reset_in] [get_bd_pins system_rst/mb_debug_sys_rst]
connect_bd_net [get_bd_pins one/dout] [get_bd_pins system_rst/dcm_locked]
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] [get_bd_pins system_rst/slowest_sync_clk] [get_bd_pins compute/clk]
connect_bd_net [get_bd_pins system_rst/peripheral_aresetn] [get_bd_pins compute/resetn]
for {set i 0} {$i<6} {incr i} {
 create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 mem_$i
 set_property -dict [list CONFIG.NUM_SI 1 CONFIG.NUM_MI 1] [get_bd_cells mem_$i]
 create_bd_cell -type ip -vlnv xilinx.com:ip:axi_register_slice:2.1 slice_$i
 connect_bd_intf_net [get_bd_intf_pins compute/M${i}_AXI] [get_bd_intf_pins slice_$i/S_AXI]
 connect_bd_intf_net [get_bd_intf_pins slice_$i/M_AXI] [get_bd_intf_pins mem_$i/S00_AXI]
 if {$i<4} {set ps HP$i; set gp [expr {$i+2}];set psclock saxihp${i}_fpd_aclk} else {set p [expr {$i-4}];set ps HPC$p;set gp $p;set psclock saxihpc${p}_fpd_aclk}
 connect_bd_intf_net [get_bd_intf_pins mem_$i/M00_AXI] [get_bd_intf_pins zynq_ultra_ps_e_0/S_AXI_${ps}_FPD]
 connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] [get_bd_pins mem_$i/aclk] [get_bd_pins slice_$i/aclk] [get_bd_pins zynq_ultra_ps_e_0/$psclock]
 connect_bd_net [get_bd_pins system_rst/peripheral_aresetn] [get_bd_pins mem_$i/aresetn] [get_bd_pins slice_$i/aresetn]
 create_bd_addr_seg -range 2G -offset 0x0 [get_bd_addr_spaces compute/M${i}_AXI] [get_bd_addr_segs zynq_ultra_ps_e_0/SAXIGP${gp}/${ps}_DDR_LOW] SEG_DDR_$i
}
create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 control_smc
set_property -dict [list CONFIG.NUM_SI 1 CONFIG.NUM_MI 1] [get_bd_cells control_smc]
connect_bd_intf_net [get_bd_intf_pins zynq_ultra_ps_e_0/M_AXI_HPM1_FPD] [get_bd_intf_pins control_smc/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins control_smc/M00_AXI] [get_bd_intf_pins compute/S_AXI]
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] [get_bd_pins control_smc/aclk] [get_bd_pins zynq_ultra_ps_e_0/maxihpm1_fpd_aclk]
connect_bd_net [get_bd_pins system_rst/peripheral_aresetn] [get_bd_pins control_smc/aresetn]
create_bd_addr_seg -range 8K -offset 0x500000000 [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] [get_bd_addr_segs compute/S_AXI/reg0] SEG_CONTROL
# Propagate actual PS divider frequency (199999985 Hz with 33.333333MHz ref).
# This is interface metadata, not a timing exception or slower clock request.
set actual_hz 199999985
foreach bus {S_AXI M0_AXI M1_AXI M2_AXI M3_AXI M4_AXI M5_AXI} {
 set_property CONFIG.FREQ_HZ $actual_hz [get_bd_intf_pins compute/$bus]
}
validate_bd_design
save_bd_design
write_bd_tcl -force topology.tcl
puts QWEN_PLATFORM_BD_PASS
