# Set the default time format
set_time_format -unit ns -decimal_places 3

# Create shorthand names for clocks
set MAIN_CLOCK [get_clocks {h2f_user0_clk_src}]

# Create a virtual clock for the MAIN_CLOCK for use with IO timing
create_clock -name MAIN_CLOCK_virt -period [get_clock_info -period $MAIN_CLOCK]

# Set a loose/small output delay for LED PIOs to complete the I/O constraint requirement.
set_output_delay -source_latency_included -clock [get_clocks MAIN_CLOCK_virt] [expr {0.1 * [get_clock_info -period MAIN_CLOCK_virt]}] [get_ports {fpga_user_leds[*]}]
set_multicycle_path -from $MAIN_CLOCK -to [get_clocks MAIN_CLOCK_virt] -setup -end 3
set_multicycle_path -from $MAIN_CLOCK -to [get_clocks MAIN_CLOCK_virt] -hold -end 2

# Set a loose/small input delay for button PIOs to complete the I/O constraint requirement.
set_input_delay -source_latency_included -clock [get_clocks MAIN_CLOCK_virt] [expr {0.1 * [get_clock_info -period MAIN_CLOCK_virt]}] [get_ports {fpga_user_push_buttons[*]}]

# Set asynchronous clock groups between hps_internal_osc and system main clock.
set_clock_groups -asynchronous -group [get_clocks {hps_internal_osc}] -group $MAIN_CLOCK

# Set multicycle path for warm_reset_handshake signal
set_multicycle_path 2 -setup -from [get_registers {*|u_agilex_hps|intel_agilex_5_soc_inst|sm_hps|sundancemesa_hps_inst~intosc_clk.reg}] -to [get_registers {*|u_agilex_hps|intel_agilex_5_soc_inst|sm_hps|sundancemesa_hps_inst~intosc_clk.reg}]
set_multicycle_path 1 -hold -from [get_registers {*|u_agilex_hps|intel_agilex_5_soc_inst|sm_hps|sundancemesa_hps_inst~intosc_clk.reg}] -to [get_registers {*|u_agilex_hps|intel_agilex_5_soc_inst|sm_hps|sundancemesa_hps_inst~intosc_clk.reg}]

# Use -no_synchronizer for the following intra-clock false paths
set_false_path -no_synchronizer -from [get_registers {*|u_clks_and_rsts|clks_and_rsts|fpga_reset_n_sync|dreg[1]}] -to [get_registers {*|altera_reset_synchronizer_int_chain[1]}]
set_false_path -no_synchronizer -from [get_registers {*|u_fabric_subsys|rst_controller|r_sync_rst}] -to [get_registers {*|altera_reset_synchronizer_int_chain[1]}]






# *********************************************************************
# Time Information
# *********************************************************************
set_time_format -unit ns -decimal_places 3

# *********************************************************************
# Create Clocks
# *********************************************************************
#derive_clock_uncertainty
#------------------------------------------------------------------------------

# EMAC0 RGMII to the Microchip KSZ9131 PHY
#
# rgmii_timing.tcl creates every RGMII clock, I/O delay and exception from the
# parameter array below (API and equations: RGMII_TIMING_SDC.md; this design's
# analysis and results: baseline_a55_rgmii_timing.md). Report from a Timing
# Analyzer session with:
#   rgmii::report aws_emac0_rgmii
#
# Speed:  rgmii_mbps below selects the one speed this SDC constrains. It is 100
#         for now because a Quartus fitter bug prevents routing the fast RXC
#         pin clock to the RX DDIO registers, which fails RX hold at 1000
#         Mb/s. To constrain 1000 Mb/s once that is fixed, change only
#         "set rgmii_mbps 100" to 1000. The speed's launch clock is the only
#         speed-specific array entry and tx.clock_source_pin is the same HPS
#         pin at every speed, so nothing else changes. The PHY and board
#         values below do not depend on speed.
#
# PHY:    Microchip KSZ9131RNX, datasheet DS00002841B
#   RX:   RGMII internal delay off, so RXC and RXD/RX_CTL leave the PHY edge
#         aligned. DS00002841B has no RGMII output timing table for RXC
#         internal delay disabled (Table 6-14 covers delay enabled only), so
#         the authoritative value is the RGMII specification
#         (RGMIIv2_0_final_hp.pdf): RGMII v2.0, section 3.3, Table 2,
#         TskewT, data to clock output skew at the transmitter, -500 ps min,
#         +500 ps max. On RX the PHY is the transmitter. Entered as
#         phy.rx.model tco with tco_min_ns -0.5 and tco_max_ns 0.5.
#         Table 2 does not relax TskewT at 10/100 Mb/s, so the same values
#         apply at every speed (conservative there).
#   TX:   TXC internal delay is on in the PHY. DS00002841D section 6.6.4 has
#         no timing table for that mode. Table 6-17 (TXC internal delay
#         disabled; Table 6-13 in DS00002841B) is setup 0.8 ns and hold
#         0.8 ns at the pins, at 1000, 100 and 10 Mb/s. Section 4.9.3 says
#         the TX DLL adds a fixed 2 ns to TXC. The pin requirement is that
#         table shifted by the DLL: setup 0.8 - 2.0 = -1.2 ns, hold
#         0.8 + 2.0 = 2.8 ns. Pad skew stays at the register default.
# RXC:    The emac_0_rx_clk pin clocks the RX DDIO capture registers directly,
#         so clock and data share the I/O bank and track across PVT. The
#         library creates aws_emac0_rx_<speed> on that pin; it is the sole RX
#         clock. Centre RXC in the edge-aligned window with the IOE input
#         delay chains in the QSF.
# TXC:    tx.clock_source_pin is the HPS EMAC0 TX clock pin; at 10/100 Mb/s
#         the converter's clock mux drives the same pin.
# Mode:   RX internal delay off, TX internal delay on (rgmii-txid). The
#         Agilex 5 HPS EMAC and GMII-to-RGMII adapter insert neither delay.
#         KSZ9131: bypass rxdll = 1 (not the power-on default; the RX DLL is
#         on at reset) and bypass txdll = 0 (register 4Dh bit 12; the
#         power-on default is 1, bypassed). Linux must select
#         phy-mode = "rgmii-txid" and must not override the pad-skew
#         registers. The a5ed028 and Critical Link board patches do.
#         The FPGA centres RXC in the RX data window. It does not add the
#         TXC delay; the PHY DLL does.
set rgmii_timing_library [file join [file dirname [info script]] rgmii_timing.tcl]
source $rgmii_timing_library

array unset emac1_rgmii
array set emac1_rgmii {
    name                             emac1
    report_name                      {EMAC1 RGMII}
    constrain_speeds                 {1000}
    implementation.edge_relationship same_polarity_ddr

    rx.clock_port                    GBE_RX_CLK
    rx.data_ports                    {GBE_RXD0 GBE_RXD1 GBE_RXD2 GBE_RXD3 }
    rx.control_port                  GBE_RX_CTL
    tx.clock_port                    GBE_TX_CLK
    tx.data_ports                    {GBE_TXD0 GBE_TXD1 GBE_TXD2 GBE_TXD3}
    tx.control_port                  GBE_TX_CTL
    tx.clock_source_pin              ddr_gpio_inst|gpio_0|core|i_loop[0].altera_gpio_bit_i|out_path.out_path_fr.fr_out_data_ddio|dataout

    tx.hps_clock.name                emac1_phy_txclk_o_hio
    tx.hps_clock.source_node         u_baseline_top|u_shell_subsys|u_hps_subsys|u_agilex_hps|intel_agilex_5_soc_inst|sm_hps|sundancemesa_hps_inst~int_emac1_clk
    tx.hps_clock.target_register     u_baseline_top|u_shell_subsys|u_hps_subsys|u_agilex_hps|intel_agilex_5_soc_inst|sm_hps|sundancemesa_hps_inst~int_emac1_clk.reg
    tx.hps_clock.master_clock        int_emac1_clk
    speed.1000.tx.launch_clock       emac1_phy_txclk_o_hio
    speed.100.tx.launch_clock        25M_2MUX1_0
    speed.10.tx.launch_clock         2_5M_2MUX1_0

    phy.rx.model                     tco
    phy.rx.tco_min_ns                -0.5
    phy.rx.tco_max_ns                0.5
    phy.tx.model                     setup_hold
    phy.tx.setup_ns                  -1.2
    phy.tx.hold_ns                   2.8

    board.GBE_RXD0.delay_ns {0.0 0.02}
    board.GBE_RXD1.delay_ns {0.0 0.02}
    board.GBE_RXD2.delay_ns {0.0 0.02}
    board.GBE_RXD3.delay_ns {0.0 0.02}
    board.GBE_RX_CTL.delay_ns {0.0 0.02}
    board.GBE_TXD0.delay_ns {0.0 0.02}
    board.GBE_TXD1.delay_ns {0.0 0.02}
    board.GBE_TXD2.delay_ns {0.0 0.02}
    board.GBE_TXD3.delay_ns {0.0 0.02}
    board.GBE_TX_CTL.delay_ns {0.0 0.02}
    board.GBE_TX_CLK.delay_ns {0.0 0.02}
    board.GBE_RX_CLK.delay_ns {0.0 0.02}
}

foreach emac1_speed $emac1_rgmii(constrain_speeds) {
    rgmii::constrain emac1_rgmii $emac1_speed
}

# The 10 and 100 Mb/s converter clocks are exclusive with the 1000 Mb/s TX
# clocks through the library. They are also exclusive with each other.
set_clock_groups -logically_exclusive \
    -group [get_clocks 2_5M_2MUX1_0] \
    -group [get_clocks 25M_2MUX1_0]

# Those mux clocks are not the PHY RX clock. Keep them asynchronous to the
# pin clock, which times both the capture and fabric RX logic.
set_clock_groups -asynchronous \
    -group [get_clocks {2_5M_2MUX1_0 25M_2MUX1_0}] \
    -group [get_clocks emac1_rx_1000]

# MDIO/MDC stays outside the RGMII library.
set_max_skew -to [get_ports "*GBE_MD*"] 5
set_input_delay  -clock [get_clocks emac1_mdc_clk] -source_latency_included -max 20 [get_ports GBE_MDIO]
set_input_delay  -clock [get_clocks emac1_mdc_clk] -source_latency_included -min 0  [get_ports GBE_MDIO]

proc report_design_timing {} {
    rgmii::report emac1_rgmii
}


# LTPI constraints
set ltpi_pll "u_baseline_top|u_fabric_subsys|ltpi_0|ltpi_0|ltpi_top_controller|mgmt_ltpi_top_inst|mgmt_phy_top_inst|inst_phy_pll|phy_pll"
set ltpi_pll_params [glob ip/fabric_subsys/a5e_ltpi_0/altera_iopll_*/synth/*_parameters.tcl]
source $ltpi_pll_params
set ltpi_pll_core [regsub {_parameters\.tcl$} [file tail $ltpi_pll_params] ""]
set ltpi_pll_gen [set ::GLOBAL_top_${ltpi_pll_core}_gen_clock_data]

set ltpi_sdc_mhz 200
if {$ltpi_sdc_mhz} {
    set ltpi_mul $ltpi_sdc_mhz
    set ltpi_div 25
} else {
    set ltpi_mul [dict get $ltpi_pll_gen outclk0 multiply_by]
    set ltpi_div [dict get $ltpi_pll_gen outclk0 divide_by]
}
set ltpi_t [expr {40.0 * $ltpi_div / $ltpi_mul}]

foreach i {0 1} {
    create_generated_clock -name ${ltpi_pll}_outclk$i \
        -source [get_pins "${ltpi_pll}|tennm_ph2_iopll|ref_clk0"] \
        -multiply_by $ltpi_mul \
        -divide_by $ltpi_div \
        -phase [dict get $ltpi_pll_gen outclk$i phase] \
        -duty_cycle [dict get $ltpi_pll_gen outclk$i duty_cycle] \
        [get_registers "${ltpi_pll}|tennm_ph2_iopll~c${i}cntr_reg"]
}
set_false_path -through [get_pins "${ltpi_pll}|tennm_ph2_iopll|reset"]

set ltpi_rx_skew 0.5
set ltpi_tx_skew 0.5

set ltpi_rx_io 0
set ltpi_tx_io 0

if {$ltpi_rx_io} {
    create_clock -name LTPI_RX_CLK_VIRT -period $ltpi_t
    create_clock -name LTPI_RX_CLK -period $ltpi_t -waveform [list [expr {$ltpi_t / 4}] [expr {3 * $ltpi_t / 4}]] [get_ports {LTPI_RX_CLK}]
    foreach edge {{} -clock_fall} {
        set_input_delay -clock LTPI_RX_CLK_VIRT {*}$edge -max $ltpi_rx_skew [get_ports {LTPI_RX_DATA}] -add_delay
        set_input_delay -clock LTPI_RX_CLK_VIRT {*}$edge -min [expr {-$ltpi_rx_skew}] [get_ports {LTPI_RX_DATA}] -add_delay
    }
    set_false_path -setup -rise_from [get_clocks LTPI_RX_CLK_VIRT] -fall_to [get_clocks LTPI_RX_CLK]
    set_false_path -setup -fall_from [get_clocks LTPI_RX_CLK_VIRT] -rise_to [get_clocks LTPI_RX_CLK]
    set_false_path -hold -rise_from [get_clocks LTPI_RX_CLK_VIRT] -rise_to [get_clocks LTPI_RX_CLK]
    set_false_path -hold -fall_from [get_clocks LTPI_RX_CLK_VIRT] -fall_to [get_clocks LTPI_RX_CLK]
} else {
    create_clock -name LTPI_RX_CLK -period $ltpi_t [get_ports {LTPI_RX_CLK}]
}

if {$ltpi_tx_io} {
    create_generated_clock -name LTPI_TX_CLK_FWD \
        -source [get_pins -compatibility_mode {*lvdstxclk_inst|*|out_path.out_path_fr.fr_out_data_ddio|clk}] \
        [get_ports {LTPI_TX_CLK}]
    foreach edge {{} -clock_fall} {
        set_output_delay -clock LTPI_TX_CLK_FWD {*}$edge -max [expr {$ltpi_t / 4 - $ltpi_tx_skew}] [get_ports {LTPI_TX_DATA}] -add_delay
        set_output_delay -clock LTPI_TX_CLK_FWD {*}$edge -min [expr {$ltpi_tx_skew - $ltpi_t / 4}] [get_ports {LTPI_TX_DATA}] -add_delay
    }
    set_false_path -setup -rise_from [get_clocks ${ltpi_pll}_outclk*] -fall_to [get_clocks LTPI_TX_CLK_FWD]
    set_false_path -setup -fall_from [get_clocks ${ltpi_pll}_outclk*] -rise_to [get_clocks LTPI_TX_CLK_FWD]
    set_false_path -hold -rise_from [get_clocks ${ltpi_pll}_outclk*] -rise_to [get_clocks LTPI_TX_CLK_FWD]
    set_false_path -hold -fall_from [get_clocks ${ltpi_pll}_outclk*] -fall_to [get_clocks LTPI_TX_CLK_FWD]
}

set_clock_groups -asynchronous \
    -group [get_clocks -nowarn {h2f_user0_clk_src u0|hps_subsys|iopll_0|*}] \
    -group [get_clocks -nowarn {h2f_user1_clk_src}] \
    -group [get_clocks -nowarn "${ltpi_pll}_outclk* LTPI_TX_CLK_FWD"] \
    -group [get_clocks -nowarn {LTPI_RX_CLK LTPI_RX_CLK_VIRT}]