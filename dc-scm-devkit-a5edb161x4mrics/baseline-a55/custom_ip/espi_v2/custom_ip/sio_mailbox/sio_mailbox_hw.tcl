# Super I/O mailbox (LDN 0x0E): 32 data registers, status, doorbells, flow
# control and interrupt enables. BMC side in the aspeed-lpc-mbox register
# layout. See docs/user/sio_mailbox.md.

package require -exact qsys 16.1

set_module_property NAME sio_mailbox
set_module_property VERSION 1.1
set_module_property DISPLAY_NAME "OmniMC Super I/O Mailbox"
set_module_property DESCRIPTION "Super I/O mailbox (LDN 0x0E): 32 data registers shared by the host and the BMC, per-register status and interrupt enables, a doorbell each way and flow control. BMC side in the aspeed-lpc-mbox register layout. See docs/user/sio_mailbox.md."
set_module_property GROUP "Interface Protocols/Serial"
set_module_property AUTHOR "Altera"
set_module_property SUPPORTED_DEVICE_FAMILIES {"Agilex 5" "Agilex 3" "Agilex 7"}
set_module_property INSTANTIATE_IN_SYSTEM_MODULE true
set_module_property EDITABLE true

add_fileset synthesis_fileset QUARTUS_SYNTH proc_add_synth_file
set_fileset_property synthesis_fileset TOP_LEVEL sio_mailbox
add_fileset sim_verilog_fileset SIM_VERILOG proc_add_synth_file
set_fileset_property sim_verilog_fileset TOP_LEVEL sio_mailbox

proc proc_add_synth_file {entity_name} {
    add_fileset_file sio_mailbox.sv SYSTEM_VERILOG PATH "sio_mailbox.sv"
}

add_interface clock clock end
set_interface_property clock ENABLED true
add_interface_port clock clk clk Input 1

add_interface reset reset end
set_interface_property reset associatedClock clock
set_interface_property reset synchronousEdges BOTH
set_interface_property reset ENABLED true
add_interface_port reset reset_n reset_n Input 1

# Host side: mailbox register k at byte address k (0x00-0x2F).
add_interface host avalon end
set_interface_property host associatedClock clock
set_interface_property host associatedReset reset
set_interface_property host addressUnits SYMBOLS
set_interface_property host bitsPerSymbol 8
set_interface_property host maximumPendingReadTransactions 1
set_interface_property host readLatency 0
set_interface_property host timingUnits Cycles
set_interface_property host ENABLED true
add_interface_port host host_address address Input 6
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

# Level request to the host (STR & HIE, or the BMC's doorbell), for an IRQ
# mapper; this IP does not generate SerIRQ.
add_interface host_irq conduit end
set_interface_property host_irq associatedClock clock
set_interface_property host_irq associatedReset reset
set_interface_property host_irq ENABLED true
add_interface_port host_irq host_irq irq Output 1

# SignalTap debug port: a fixed bit map of the IP's state and a one-clock
# pulse on its main error. See the user guide's Debug section.
add_interface debug conduit end
set_interface_property debug associatedClock clock
set_interface_property debug associatedReset reset
add_interface_port debug dbg_bus dbg_bus Output 48
add_interface_port debug dbg_trig dbg_trig Output 1
