

#LVDS Constraints
create_clock -period "200.000 MHz" -name LVDS_RXCLK [get_ports {LTPI_RX_CLK}]
create_clock -name SCM_REFCLK -period 10.000 [get_ports {scm_clk_100}]

# from scmfpga/build_sbist/build_files/common/nodelink.sdc
create_clock -name virtual_clk_200 -period 5.000 -waveform { 1.25 3.75 }
set_input_delay -source_latency_included -clock { virtual_clk_200 } -max  0.1 [get_ports {LTPI_RX_DATA}]
set_input_delay -source_latency_included -clock { virtual_clk_200 } -min -0.1 [get_ports {LTPI_RX_DATA}] -add_delay
#set_input_delay -source_latency_included -clock { virtual_clk_200 } -max  0.1 [get_ports {LTPI_RX_DATA(n)}]
#set_input_delay -source_latency_included -clock { virtual_clk_200 } -min -0.1 [get_ports {LTPI_RX_DATA(n)}] -add_delay


set_false_path -hold -to {LTPI_TX_CLK}
#set_false_path -hold -to {LTPI_TX_CLK(n)}
set_false_path -hold -to {LTPI_TX_DATA}
#set_false_path -hold -to {LTPI_TX_DATA(n)}


# from scmfpga/build_sbist/build_files/common/false_paths.sdc
set_false_path -from [get_keepers -no_duplicates {*gen_ext_link.gen_ext_clk.gen_ag5_ext_clk_mux.clk_mux0_controller|intelclkctrl_0|clksel_inst|ena_r*[1]}]
set_false_path -from [get_keepers -no_duplicates {*gen_ext_link.gen_ext_clk.gen_ag5_ext_clk_mux.clk_mux0_controller|intelclkctrl_0|clksel_inst|ena_r*[0]}]
set_false_path -from [get_keepers -no_duplicates {*gen_ext_link.gen_ext_clk.gen_ag5_ext_clk_mux.clk_mux1_controller|intelclkctrl_0|clksel_inst|ena_r*[1]}]
set_false_path -from [get_keepers -no_duplicates {*gen_ext_link.gen_ext_clk.gen_ag5_ext_clk_mux.clk_mux1_controller|intelclkctrl_0|clksel_inst|ena_r*[0]}]

set_false_path -to [get_keepers -no_duplicates {*gen_ext_link.gen_ext_clk.gen_ag5_ext_clk_mux.clk_mux1_controller|intelclkctrl_0|clksel_inst|ena_r0[1]}]
set_false_path -to [get_keepers -no_duplicates {*gen_ext_link.gen_ext_clk.gen_ag5_ext_clk_mux.clk_mux1_controller|intelclkctrl_0|clkena_inst~en_reg}]

# multicycles 
set_multicycle_path -from [get_clocks {h2f_user0_clk_src}] -to [get_clocks {u_ltpi_clkgen|iopll_0_outclk0}] -setup -start 2
set_multicycle_path -from [get_clocks {h2f_user0_clk_src}] -to [get_clocks {u_ltpi_clkgen|iopll_0_outclk1}] -setup -start 2
set_multicycle_path -from [get_clocks {h2f_user0_clk_src}] -to [get_clocks {u_ltpi_clkgen|iopll_0_outclk2}] -setup -start 2
set_multicycle_path -from [get_clocks {h2f_user0_clk_src}] -to [get_clocks {u_ltpi_clkgen|iopll_0_outclk3}] -setup -start 2

set_multicycle_path -from [get_clocks {h2f_user0_clk_src}] -to [get_clocks {u_ltpi_clkgen|iopll_0_outclk0}] -hold -end 2
set_multicycle_path -from [get_clocks {h2f_user0_clk_src}] -to [get_clocks {u_ltpi_clkgen|iopll_0_outclk1}] -hold -end 2
set_multicycle_path -from [get_clocks {h2f_user0_clk_src}] -to [get_clocks {u_ltpi_clkgen|iopll_0_outclk2}] -hold -end 2
set_multicycle_path -from [get_clocks {h2f_user0_clk_src}] -to [get_clocks {u_ltpi_clkgen|iopll_0_outclk3}] -hold -end 2
