# Super I/O configuration endpoint: index/data configuration ports, logical
# devices 02 (SUART1), 03 (SUART2) and 0x0E (mailbox), and the BMC's view of
# the global scratch and software-interrupt registers. Identity and reset
# values are parameters; presets/ast2600.qprs sets them for an AST2600. See
# docs/user/sio_config.md.

package require -exact qsys 16.1

set_module_property NAME sio_config
set_module_property VERSION 1.2
set_module_property DISPLAY_NAME "OmniMC Super I/O Configuration"
set_module_property DESCRIPTION "Super I/O configuration ports (index/data) with UART and mailbox logical devices, publishing their bases to the Host I/O adapter. Presets: presets/ast2600.qprs. See docs/user/sio_config.md."
set_module_property GROUP "Interface Protocols/Serial"
set_module_property AUTHOR "Altera"
set_module_property SUPPORTED_DEVICE_FAMILIES {"Agilex 5" "Agilex 3" "Agilex 7"}
set_module_property INSTANTIATE_IN_SYSTEM_MODULE true
set_module_property EDITABLE true

add_fileset synthesis_fileset QUARTUS_SYNTH proc_add_synth_file
set_fileset_property synthesis_fileset TOP_LEVEL sio_config
add_fileset sim_verilog_fileset SIM_VERILOG proc_add_synth_file
set_fileset_property sim_verilog_fileset TOP_LEVEL sio_config

proc proc_add_synth_file {entity_name} {
    add_fileset_file sio_config.sv SYSTEM_VERILOG PATH "sio_config.sv"
}

# Each row: parameter, label, default, description. All are 8-bit values
# shown in hexadecimal; none is derived, so a preset can set every one.
add_display_item "" Identity GROUP
add_display_item "" "LDN 02 SUART1 COM1" GROUP
add_display_item "" "LDN 03 SUART2 COM2" GROUP
add_display_item "" "LDN 0E mailbox" GROUP
proc add_byte {p label def group desc} {
    add_parameter $p INTEGER $def
    set_parameter_property $p DISPLAY_NAME $label
    set_parameter_property $p DISPLAY_HINT hexadecimal
    set_parameter_property $p ALLOWED_RANGES 0:255
    set_parameter_property $p HDL_PARAMETER true
    set_parameter_property $p DESCRIPTION $desc
    add_display_item $group $p PARAMETER
}
add_byte CHIP_ID "Chip ID (index 0x20)" 0x00 Identity "Read-only identification at global index 0x20. Host writes do not change it."
add_byte SCR28_RESET "Index 0x28 reset value" 0x00 Identity "Reset value of the first BMC-to-host scratch register (global index 0x28)."
foreach {ldn group v30 v60 v61 v70 v71} {
    2 "LDN 02 SUART1 COM1" 0x00 0x03 0xF8 0x04 0x02
    3 "LDN 03 SUART2 COM2" 0x00 0x02 0xF8 0x03 0x02
    E "LDN 0E mailbox"      0x00 0x0C 0xC0 0x09 0x01
} {
    add_byte LDN${ldn}_30 "Index 0x30 (enable) reset" $v30 $group "Bit 0 enables the device. Reset by host platform reset."
    add_byte LDN${ldn}_60 "Index 0x60 (base high) reset" $v60 $group "I/O base bits 15:8."
    add_byte LDN${ldn}_61 "Index 0x61 (base low) reset" $v61 $group "I/O base bits 7:0 (the low bits the device does not decode read 0)."
    add_byte LDN${ldn}_70 "Index 0x70 (IRQ) reset" $v70 $group "Host IRQ number, bits 3:0."
    add_byte LDN${ldn}_71 "Index 0x71 (IRQ type) reset" $v71 $group "Host IRQ type, bits 1:0."
}

add_interface clock clock end
set_interface_property clock ENABLED true
add_interface_port clock clk clk Input 1

add_interface reset reset end
set_interface_property reset associatedClock clock
set_interface_property reset synchronousEdges BOTH
set_interface_property reset ENABLED true
add_interface_port reset reset_n reset_n Input 1

# Host platform reset (the Target's PLTRST# virtual wire), active low.
add_interface pltrst conduit end
set_interface_property pltrst associatedClock clock
set_interface_property pltrst associatedReset reset
set_interface_property pltrst ENABLED true
add_interface_port pltrst pltrst_n pltrst_n Input 1

# Host side: index at 0x0, data at 0x4.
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

# BMC side.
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

# Published LDN resources, to the Host I/O adapter's sio_resources.
add_interface sio_resources conduit end
set_interface_property sio_resources associatedClock clock
set_interface_property sio_resources associatedReset reset
set_interface_property sio_resources ENABLED true
foreach {dev} {com1 com2 mbox} {
    add_interface_port sio_resources res_${dev}_en ${dev}_en Output 1
    add_interface_port sio_resources res_${dev}_base ${dev}_base Output 16
    add_interface_port sio_resources res_${dev}_irq ${dev}_irq Output 4
}

# IRQ routes, to irq_mapper's sio_routes: each LDN's enable, IRQ (0x70) and
# IRQ type (0x71[1:0]).
add_interface irq_routes conduit end
set_interface_property irq_routes associatedClock clock
set_interface_property irq_routes associatedReset reset
set_interface_property irq_routes ENABLED true
foreach {dev} {com1 com2 mbox} {
    add_interface_port irq_routes rt_${dev}_en ${dev}_en Output 1
    add_interface_port irq_routes rt_${dev}_irq ${dev}_irq Output 4
    add_interface_port irq_routes rt_${dev}_type ${dev}_type Output 2
}

# SignalTap debug port: a fixed bit map of the IP's state and a one-clock
# pulse on its main error. See the user guide's Debug section.
add_interface debug conduit end
set_interface_property debug associatedClock clock
set_interface_property debug associatedReset reset
add_interface_port debug dbg_bus dbg_bus Output 16
add_interface_port debug dbg_trig dbg_trig Output 1
