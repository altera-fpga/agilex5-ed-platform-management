# I/O write snoop (POST codes) with a FIFO per channel. BMC side compatible
# with Linux aspeed-lpc-snoop (aspeed,ast2600-lpc-snoop). See
# docs/user/lpc_snoop.md.

package require -exact qsys 16.1

set_module_property NAME lpc_snoop
set_module_property VERSION 1.2
set_module_property DISPLAY_NAME "OmniMC Port 80 Snoop"
set_module_property DESCRIPTION "Captures host writes to up to two I/O ports (POST codes at 0x80), with a FIFO per channel. BMC side compatible with Linux aspeed-lpc-snoop. See docs/user/lpc_snoop.md."
set_module_property GROUP "Interface Protocols/Serial"
set_module_property AUTHOR "Altera"
set_module_property SUPPORTED_DEVICE_FAMILIES {"Agilex 5" "Agilex 3" "Agilex 7"}
set_module_property INSTANTIATE_IN_SYSTEM_MODULE true
set_module_property EDITABLE true

add_fileset synthesis_fileset QUARTUS_SYNTH proc_add_synth_file
set_fileset_property synthesis_fileset TOP_LEVEL lpc_snoop
add_fileset sim_verilog_fileset SIM_VERILOG proc_add_synth_file
set_fileset_property sim_verilog_fileset TOP_LEVEL lpc_snoop

proc proc_add_synth_file {entity_name} {
    add_fileset_file lpc_snoop.sv SYSTEM_VERILOG PATH "lpc_snoop.sv"
}

add_parameter DEPTH INTEGER 16
set_parameter_property DEPTH DISPLAY_NAME "FIFO depth per channel"
set_parameter_property DEPTH ALLOWED_RANGES {1 2 4 8 16}
set_parameter_property DEPTH HDL_PARAMETER true
set_parameter_property DEPTH DESCRIPTION "Bytes each channel holds before a host write is dropped (and counted in DIAG). 1 is a single latch."

add_parameter PORT0 INTEGER 128
set_parameter_property PORT0 DISPLAY_NAME "Channel 0 host port"
set_parameter_property PORT0 DISPLAY_HINT hexadecimal
set_parameter_property PORT0 ALLOWED_RANGES 0:65535
set_parameter_property PORT0 HDL_PARAMETER true
set_parameter_property PORT0 DESCRIPTION "The port the Host I/O adapter sends to channel 0 (0x80, POST codes). DIAG2 reports when SNPWADR programs another."

add_parameter PORT1 INTEGER 0
set_parameter_property PORT1 DISPLAY_NAME "Channel 1 host port"
set_parameter_property PORT1 DISPLAY_HINT hexadecimal
set_parameter_property PORT1 ALLOWED_RANGES 0:65535
set_parameter_property PORT1 HDL_PARAMETER true
set_parameter_property PORT1 DESCRIPTION "The port routed to channel 1, if any (0: none)."

add_interface clock clock end
set_interface_property clock ENABLED true
add_interface_port clock clk clk Input 1

add_interface reset reset end
set_interface_property reset associatedClock clock
set_interface_property reset synchronousEdges BOTH
set_interface_property reset ENABLED true
add_interface_port reset reset_n reset_n Input 1

# Host side: channel 0 at 0x0, channel 1 at 0x4.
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

# POST codes for LEDs: the last byte written to each channel and a one-clock
# strobe per write. Cleared only by reset (the BMC's reset).
add_interface post conduit end
set_interface_property post associatedClock clock
set_interface_property post associatedReset reset
add_interface_port post post0_code post0_code Output 8
add_interface_port post post0_strobe post0_strobe Output 1
add_interface_port post post1_code post1_code Output 8
add_interface_port post post1_strobe post1_strobe Output 1

# SignalTap debug port: a fixed bit map of the IP's state and a one-clock
# pulse on its main error. See the user guide's Debug section.
add_interface debug conduit end
set_interface_property debug associatedClock clock
set_interface_property debug associatedReset reset
add_interface_port debug dbg_bus dbg_bus Output 32
add_interface_port debug dbg_trig dbg_trig Output 1
