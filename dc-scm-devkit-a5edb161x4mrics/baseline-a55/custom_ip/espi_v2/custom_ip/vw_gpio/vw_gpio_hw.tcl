package require -exact qsys 16.1

set_module_property NAME vw_gpio
set_module_property VERSION 1.0
set_module_property DISPLAY_NAME "OmniMC Virtual-Wire GPIO"
set_module_property DESCRIPTION "eSPI virtual-wire GPIO expander on the eSPI Target's vw_ext port: GPIO groups on VW indexes 0x80 onward (the Avenue City BMC vGPIO range 0x80-0x8F by default), one direction per group, from pins or firmware, and the GP50 indexes 0x50-0x5F. See docs/user/vw_gpio.md."
set_module_property GROUP "Interface Protocols/Serial"
set_module_property AUTHOR "Altera"
set_module_property SUPPORTED_DEVICE_FAMILIES {"Agilex 5" "Agilex 3" "Agilex 7"}
set_module_property INSTANTIATE_IN_SYSTEM_MODULE true
set_module_property EDITABLE true

add_fileset synthesis_fileset QUARTUS_SYNTH proc_add_synth_file
set_fileset_property synthesis_fileset TOP_LEVEL vw_gpio
add_fileset sim_verilog_fileset SIM_VERILOG proc_add_synth_file
set_fileset_property sim_verilog_fileset TOP_LEVEL vw_gpio

proc proc_add_synth_file {entity_name} {
    add_fileset_file espi_avmm_axil.sv SYSTEM_VERILOG PATH "../espi_common/espi_avmm_axil.sv"
    add_fileset_file vw_gpio_csr.sv SYSTEM_VERILOG PATH "vw_gpio_csr.sv"
    add_fileset_file vw_gpio.sv SYSTEM_VERILOG PATH "vw_gpio.sv"
}

set_module_property ELABORATION_CALLBACK elaboration

add_parameter GROUPS INTEGER 16
set_parameter_property GROUPS DISPLAY_NAME "GPIO groups"
set_parameter_property GROUPS ALLOWED_RANGES 1:32
set_parameter_property GROUPS HDL_PARAMETER true
set_parameter_property GROUPS DESCRIPTION "Groups of four GPIOs on VW indexes 0x80 to 0x80 + GROUPS - 1. 16 covers the Avenue City BMC vGPIO range 0x80-0x8F; 32 covers 0x80-0x9F."

add_parameter GP50_EN BOOLEAN true
set_parameter_property GP50_EN DISPLAY_NAME "Receive GP50 indexes 0x50-0x5F"
set_parameter_property GP50_EN HDL_PARAMETER true
set_parameter_property GP50_EN DESCRIPTION "Latch the 64 Host-to-Target wires of indexes 0x50-0x5F (AST2600 GP50 parity)."

add_parameter DIR_RESET STD_LOGIC_VECTOR 4294967295
set_parameter_property DIR_RESET DISPLAY_NAME "Group directions at reset"
set_parameter_property DIR_RESET DISPLAY_HINT hexadecimal
set_parameter_property DIR_RESET WIDTH 32
set_parameter_property DIR_RESET HDL_PARAMETER true
set_parameter_property DIR_RESET DESCRIPTION "Bit g: 1 group g is Target-to-Host, 0 Host-to-Target, until firmware writes DIR."

proc elaboration {} {
    set g [get_parameter_value GROUPS]
    send_message Info [format "GPIO groups on VW indexes 0x80-0x%02X (%d GPIOs)" [expr {0x80 + $g - 1}] [expr {4 * $g}]]
}

add_interface clock clock end
set_interface_property clock ENABLED true
add_interface_port clock clk clk Input 1

add_interface reset reset end
set_interface_property reset associatedClock clock
set_interface_property reset synchronousEdges BOTH
set_interface_property reset ENABLED true
add_interface_port reset reset_n reset_n Input 1

# vw: connects to the eSPI Target's vw_ext conduit (same roles, opposite
# directions).
add_interface vw conduit end
set_interface_property vw associatedClock clock
set_interface_property vw associatedReset reset
add_interface_port vw vw_out_valid vw_out_valid Output 1
add_interface_port vw vw_out_index vw_out_index Output 8
add_interface_port vw vw_out_data vw_out_data Output 8
add_interface_port vw vw_out_ready vw_out_ready Input 1
add_interface_port vw vw_out_reset vw_out_reset Input 1
add_interface_port vw vw_out_resync vw_out_resync Input 1
add_interface_port vw vw_in_valid vw_in_valid Input 1
add_interface_port vw vw_in_index vw_in_index Input 8
add_interface_port vw vw_in_data vw_in_data Input 8

# gpio: the pins (group g in bits 4g+3:4g; bits 4*GROUPS and up unused).
add_interface gpio conduit end
set_interface_property gpio associatedClock clock
set_interface_property gpio associatedReset reset
add_interface_port gpio gpio_in gpio_in Input 128
add_interface_port gpio gpio_out gpio_out Output 128

# csr: for the BMC.
add_interface csr avalon end
set_interface_property csr addressUnits SYMBOLS
set_interface_property csr associatedClock clock
set_interface_property csr associatedReset reset
set_interface_property csr bitsPerSymbol 8
set_interface_property csr maximumPendingReadTransactions 1
set_interface_property csr readLatency 0
set_interface_property csr ENABLED true
add_interface_port csr csr_address       address       Input  8
add_interface_port csr csr_read          read          Input  1
add_interface_port csr csr_write         write         Input  1
add_interface_port csr csr_writedata     writedata     Input  32
add_interface_port csr csr_byteenable    byteenable    Input  4
add_interface_port csr csr_readdata      readdata      Output 32
add_interface_port csr csr_waitrequest   waitrequest   Output 1
add_interface_port csr csr_readdatavalid readdatavalid Output 1

# irq: Host-to-Target changes, GP50 changes, ignored groups (IRQ_EN).
add_interface irq interrupt end
set_interface_property irq associatedAddressablePoint csr
set_interface_property irq associatedClock clock
set_interface_property irq associatedReset reset
add_interface_port irq irq irq Output 1

# SignalTap debug port: a fixed bit map of the IP's state and a one-clock
# pulse on its main error. See the user guide's Debug section.
add_interface debug conduit end
set_interface_property debug associatedClock clock
set_interface_property debug associatedReset reset
add_interface_port debug dbg_bus dbg_bus Output 48
add_interface_port debug dbg_trig dbg_trig Output 1
