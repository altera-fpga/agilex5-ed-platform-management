# IPMI KCS mailbox: one KCS channel between the host (through the Host I/O
# adapter's kcs manager) and the BMC (csr, with the AST2600 LPC controller
# register layout that Linux kcs_bmc_aspeed.c uses). See
# docs/user/kcs_mailbox.md.

package require -exact qsys 16.1

set_module_property NAME kcs_mailbox
set_module_property VERSION 1.2
set_module_property DISPLAY_NAME "OmniMC IPMI KCS Mailbox"
set_module_property DESCRIPTION "IPMI KCS channel. Host side on the Host I/O adapter's kcs manager; BMC side compatible with Linux kcs_bmc_aspeed (aspeed,ast2600-kcs-bmc). See docs/user/kcs_mailbox.md."
set_module_property GROUP "Interface Protocols/Serial"
set_module_property AUTHOR "Altera"
set_module_property SUPPORTED_DEVICE_FAMILIES {"Agilex 5" "Agilex 3" "Agilex 7"}
set_module_property INSTANTIATE_IN_SYSTEM_MODULE true
set_module_property EDITABLE true
set_module_property ELABORATION_CALLBACK elaboration

add_fileset synthesis_fileset QUARTUS_SYNTH proc_add_synth_file
set_fileset_property synthesis_fileset TOP_LEVEL kcs_mailbox
add_fileset sim_verilog_fileset SIM_VERILOG proc_add_synth_file
set_fileset_property sim_verilog_fileset TOP_LEVEL kcs_mailbox

proc proc_add_synth_file {entity_name} {
    add_fileset_file kcs_mailbox.sv SYSTEM_VERILOG PATH "kcs_mailbox.sv"
}

add_parameter CHANNEL INTEGER 3
set_parameter_property CHANNEL DISPLAY_NAME "KCS channel"
set_parameter_property CHANNEL ALLOWED_RANGES {1 2 3 4}
set_parameter_property CHANNEL HDL_PARAMETER true
set_parameter_property CHANNEL DESCRIPTION "Which AST2600 LPC KCS register set the csr port presents (IDR/ODR/STR offsets). Linux kcs_bmc_aspeed derives the channel from these offsets. The IPMI system interface at 0xCA2 is channel 3 on Birch Stream BMCs."

add_parameter HOST_DATA_PORT INTEGER 3234
set_parameter_property HOST_DATA_PORT DISPLAY_NAME "Host data port"
set_parameter_property HOST_DATA_PORT DISPLAY_HINT hexadecimal
set_parameter_property HOST_DATA_PORT ALLOWED_RANGES 0:65535
set_parameter_property HOST_DATA_PORT HDL_PARAMETER true
set_parameter_property HOST_DATA_PORT DESCRIPTION "The data port the Host I/O adapter decodes for this channel (0xCA2; the status/command port is the next one). DIAG reports when the BMC programs a different address."

proc elaboration {} {
    set ch [get_parameter_value CHANNEL]
    set port [get_parameter_value HOST_DATA_PORT]
    send_message Info [format "KCS channel %d, host ports 0x%X/0x%X" $ch $port [expr {$port + 1}]]
}

add_interface clock clock end
set_interface_property clock ENABLED true
add_interface_port clock clk clk Input 1

add_interface reset reset end
set_interface_property reset associatedClock clock
set_interface_property reset synchronousEdges BOTH
set_interface_property reset ENABLED true
add_interface_port reset reset_n reset_n Input 1

# Host side: data at 0x0, command/status at 0x4, one byte on lane 0.
add_interface host avalon end
set_interface_property host associatedClock clock
set_interface_property host associatedReset reset
set_interface_property host addressUnits SYMBOLS
set_interface_property host bitsPerSymbol 8
set_interface_property host maximumPendingReadTransactions 1
set_interface_property host readLatency 0
set_interface_property host timingUnits Cycles
set_interface_property host ENABLED true
add_interface_port host host_address address Input 3
add_interface_port host host_read read Input 1
add_interface_port host host_write write Input 1
add_interface_port host host_writedata writedata Input 32
add_interface_port host host_readdata readdata Output 32
add_interface_port host host_waitrequest waitrequest Output 1
add_interface_port host host_readdatavalid readdatavalid Output 1

# BMC side: AST2600 LPC controller offsets for the selected channel.
add_interface csr avalon end
set_interface_property csr associatedClock clock
set_interface_property csr associatedReset reset
set_interface_property csr addressUnits SYMBOLS
set_interface_property csr bitsPerSymbol 8
set_interface_property csr maximumPendingReadTransactions 1
set_interface_property csr readLatency 0
set_interface_property csr timingUnits Cycles
set_interface_property csr ENABLED true
add_interface_port csr csr_address address Input 9
add_interface_port csr csr_read read Input 1
add_interface_port csr csr_write write Input 1
add_interface_port csr csr_writedata writedata Input 32
add_interface_port csr csr_byteenable byteenable Input 4
add_interface_port csr csr_readdata readdata Output 32
add_interface_port csr csr_waitrequest waitrequest Output 1
add_interface_port csr csr_readdatavalid readdatavalid Output 1

add_interface irq interrupt sender
set_interface_property irq associatedClock clock
set_interface_property irq associatedReset reset
set_interface_property irq associatedAddressablePoint csr
set_interface_property irq ENABLED true
add_interface_port irq irq irq Output 1

# SignalTap debug port: a fixed bit map of the IP's state and a one-clock
# pulse on its main error. See the user guide's Debug section.
# Host interrupt, to irq_mapper's kcs conduit: the level (OBF while the
# channel is enabled) and the channel's SerIRQ enable, ID and edge type.
add_interface host_irq conduit end
set_interface_property host_irq associatedClock clock
set_interface_property host_irq associatedReset reset
set_interface_property host_irq ENABLED true
add_interface_port host_irq host_irq level Output 1
add_interface_port host_irq host_irq_en en Output 1
add_interface_port host_irq host_irq_id id Output 4
add_interface_port host_irq host_irq_edge edge Output 1

add_interface debug conduit end
set_interface_property debug associatedClock clock
set_interface_property debug associatedReset reset
add_interface_port debug dbg_bus dbg_bus Output 32
add_interface_port debug dbg_trig dbg_trig Output 1
