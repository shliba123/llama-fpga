# Z19 without a PL SODIMM. PS geometry is provisional until DDR testing passes.
set z19_board_memory_mode ps_only
source [file join [file dirname [info script]] ps_common.tcl]
proc configure_z19_board {} {
    configure_z19_ps
    set_property -dict [list \
        CONFIG.PSU__USE__M_AXI_GP0 {0} \
        CONFIG.PSU__USE__S_AXI_GP0 {1} \
        CONFIG.PSU__SAXIGP0__DATA_WIDTH {128} \
        CONFIG.PSU__SAXIGP2__DATA_WIDTH {128} \
        CONFIG.PSU__SAXIGP3__DATA_WIDTH {128} \
        CONFIG.PSU__SAXIGP4__DATA_WIDTH {128} \
        CONFIG.PSU__SAXIGP5__DATA_WIDTH {128} \
        CONFIG.PSU__CRL_APB__PL0_REF_CTRL__SRCSEL {RPLL} \
        CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ {200}] [get_bd_cells zynq_ultra_ps_e_0]
    if {[info exists ::z19_dual_hpc] && $::z19_dual_hpc} {
        set_property -dict [list CONFIG.PSU__USE__S_AXI_GP1 {1} \
            CONFIG.PSU__SAXIGP1__DATA_WIDTH {128}] [get_bd_cells zynq_ultra_ps_e_0]
    }
}
