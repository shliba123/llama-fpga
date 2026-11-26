# PS geometry from Z19_UG.pdf. Routing/training delays still need hardware validation.
# MT40A1G16KD-062E requires >=13.75 ns tAA/tRCD/tRP: at 800 MHz use
# DDR4-1600K (11 clocks), not DDR4-1600J (10 clocks / 12.5 ns).
proc configure_z19_ps {} {
    set ps [get_bd_cells zynq_ultra_ps_e_0]
    set_property -dict [list \
        CONFIG.PSU__PSS_REF_CLK__FREQMHZ {33.333333} \
        CONFIG.PSU__DDRC__MEMORY_TYPE {DDR 4} \
        CONFIG.PSU__DDRC__BUS_WIDTH {64 Bit} \
        CONFIG.PSU__DDRC__DRAM_WIDTH {16 Bits} \
        CONFIG.PSU__DDRC__DEVICE_CAPACITY {16384 MBits} \
        CONFIG.PSU__DDRC__ROW_ADDR_COUNT {17} \
        CONFIG.PSU__DDRC__COL_ADDR_COUNT {10} \
        CONFIG.PSU__DDRC__BANK_ADDR_COUNT {2} \
        CONFIG.PSU__DDRC__BG_ADDR_COUNT {1} \
        CONFIG.PSU__DDRC__RANK_ADDR_COUNT {0} \
        CONFIG.PSU__DDRC__ECC {Disabled} \
        CONFIG.PSU__CRF_APB__DDR_CTRL__FREQMHZ {800} \
        CONFIG.PSU__DDRC__SPEED_BIN {DDR4_1600K} \
        CONFIG.PSU__USE__M_AXI_GP0 {1} \
        CONFIG.PSU__USE__M_AXI_GP1 {1} \
        CONFIG.PSU__USE__M_AXI_GP2 {0} \
        CONFIG.PSU__USE__S_AXI_GP2 {1} \
        CONFIG.PSU__USE__S_AXI_GP3 {1} \
        CONFIG.PSU__USE__S_AXI_GP4 {1} \
        CONFIG.PSU__USE__S_AXI_GP5 {1} \
        CONFIG.PSU__USE__RST0 {1} \
        CONFIG.PSU__USE__CLK0 {1} \
        CONFIG.PSU__UART0__PERIPHERAL__ENABLE {1} \
        CONFIG.PSU__UART0__PERIPHERAL__IO {MIO 38 .. 39} \
        CONFIG.PSU__SD1__PERIPHERAL__ENABLE {1} \
        CONFIG.PSU__SD1__DATA_TRANSFER_MODE {4Bit} \
        CONFIG.PSU__SD1__SLOT_TYPE {SD 2.0} \
        CONFIG.PSU__SD1__PERIPHERAL__IO {MIO 46 .. 51} \
        CONFIG.PSU__SD1__GRP_CD__ENABLE {1} \
        CONFIG.PSU__SD1__GRP_CD__IO {MIO 45} \
        CONFIG.PSU_BANK_0_IO_STANDARD {LVCMOS18} \
        CONFIG.PSU_BANK_1_IO_STANDARD {LVCMOS18} \
        CONFIG.PSU_BANK_2_IO_STANDARD {LVCMOS18}] $ps
}
