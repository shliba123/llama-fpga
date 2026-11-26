# PRE-BOARD ENGINEERING PROFILE, NOT A VENDOR-VALIDATED PRESET.
# PS geometry follows Z19_UG.pdf; routing delays/training need vendor confirmation.
# PL DIMM below is the original ZCU104 4 GiB single-rank part, NOT an assertion
# that this DIMM is installed in Z19. Rebuild if actual DIMM/SPD differs.
set z19_board_memory_mode ps_pl
source [file join [file dirname [info script]] ps_common.tcl]
proc configure_z19_board {} {
    configure_z19_ps
    set_property -dict [list \
        CONFIG.C0.DDR4_MemoryType {SODIMMs} \
        CONFIG.C0.DDR4_MemoryPart {MTA8ATF51264HZ-2G1} \
        CONFIG.C0.DDR4_DataWidth {64} \
        CONFIG.C0.DDR4_Ecc {false} \
        CONFIG.C0.DDR4_AxiSelection {true} \
        CONFIG.C0.DDR4_AxiDataWidth {512} \
        CONFIG.C0.DDR4_AxiAddressWidth {32} \
        CONFIG.C0.DDR4_InputClockPeriod {5000} \
        CONFIG.C0.DDR4_TimePeriod {1250}] [get_bd_cells ddr4_0]
}
