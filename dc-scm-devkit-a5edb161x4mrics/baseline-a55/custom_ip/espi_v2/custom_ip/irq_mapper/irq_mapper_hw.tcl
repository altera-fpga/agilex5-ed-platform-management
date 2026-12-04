package require -exact qsys 16.1

set_module_property NAME irq_mapper
set_module_property VERSION 1.0
set_module_property DISPLAY_NAME "OmniMC IRQ Mapper"
set_module_property DESCRIPTION "Host interrupts as eSPI Interrupt Event virtual wires, on the eSPI Target's irq_evt port: COM1, COM2 and the SIO mailbox routed from sio_config (LDN 0x30/0x70/0x71), KCS channels from their SerIRQ fields, external inputs and firmware IRQs from CSRs. Level IRQs are OR'd, edge IRQs sent as pulses (841685 5.2.2.1). See docs/user/irq_mapper.md."
set_module_property GROUP "Interface Protocols/Serial"
set_module_property AUTHOR "Altera"
set_module_property SUPPORTED_DEVICE_FAMILIES {"Agilex 5" "Agilex 3" "Agilex 7"}
set_module_property INSTANTIATE_IN_SYSTEM_MODULE true
set_module_property EDITABLE true

add_fileset synthesis_fileset QUARTUS_SYNTH proc_add_synth_file
set_fileset_property synthesis_fileset TOP_LEVEL irq_mapper
add_fileset sim_verilog_fileset SIM_VERILOG proc_add_synth_file
set_fileset_property sim_verilog_fileset TOP_LEVEL irq_mapper

proc proc_add_synth_file {entity_name} {
    add_fileset_file espi_avmm_axil.sv SYSTEM_VERILOG PATH "../espi_common/espi_avmm_axil.sv"
    add_fileset_file irq_mapper_csr.sv SYSTEM_VERILOG PATH "irq_mapper_csr.sv"
    add_fileset_file irq_mapper.sv SYSTEM_VERILOG PATH "irq_mapper.sv"
}

set_module_property ELABORATION_CALLBACK elaboration

add_parameter KCS_PORTS INTEGER 1
set_parameter_property KCS_PORTS DISPLAY_NAME "KCS channels"
set_parameter_property KCS_PORTS ALLOWED_RANGES 0:4
set_parameter_property KCS_PORTS HDL_PARAMETER true
set_parameter_property KCS_PORTS DESCRIPTION "kcs_mailbox host_irq conduits (kcs0 to kcs3), sources 3 onward."

add_parameter EXT_SOURCES INTEGER 0
set_parameter_property EXT_SOURCES DISPLAY_NAME "External inputs"
set_parameter_property EXT_SOURCES ALLOWED_RANGES 0:8
set_parameter_property EXT_SOURCES HDL_PARAMETER true
set_parameter_property EXT_SOURCES DESCRIPTION "Asynchronous level inputs on the ext conduit, routed by EXT_ROUTE."

add_parameter SW_IRQS INTEGER 16
set_parameter_property SW_IRQS DISPLAY_NAME "Firmware IRQs"
set_parameter_property SW_IRQS ALLOWED_RANGES 0:16
set_parameter_property SW_IRQS HDL_PARAMETER true
set_parameter_property SW_IRQS DESCRIPTION "IRQs raised by BMC firmware (SW_LEVEL), routed by SW_ROUTE (AST2600 parity: 16)."

add_parameter EXT_IRQ_RESET STD_LOGIC_VECTOR 0
set_parameter_property EXT_IRQ_RESET DISPLAY_NAME "External input IRQs at reset"
set_parameter_property EXT_IRQ_RESET DISPLAY_HINT hexadecimal
set_parameter_property EXT_IRQ_RESET WIDTH 64
set_parameter_property EXT_IRQ_RESET HDL_PARAMETER true
set_parameter_property EXT_IRQ_RESET DESCRIPTION "Byte e: the IRQ of external input e until firmware writes EXT_ROUTE."

add_parameter EXT_EN_RESET STD_LOGIC_VECTOR 0
set_parameter_property EXT_EN_RESET DISPLAY_NAME "External inputs enabled at reset"
set_parameter_property EXT_EN_RESET DISPLAY_HINT hexadecimal
set_parameter_property EXT_EN_RESET WIDTH 8
set_parameter_property EXT_EN_RESET HDL_PARAMETER true
set_parameter_property EXT_EN_RESET DESCRIPTION "Bit e: external input e is enabled until firmware writes EXT_ROUTE."

proc elaboration {} {
    set k [get_parameter_value KCS_PORTS]
    set e [get_parameter_value EXT_SOURCES]
    set n [get_parameter_value SW_IRQS]
    for {set i 0} {$i < 4} {incr i} {
        set_interface_property kcs$i ENABLED [expr {$i < $k}]
    }
    set_interface_property ext ENABLED [expr {$e > 0}]
    send_message Info [format "%d sources: COM1, COM2, mailbox, %d KCS, %d external, %d firmware" \
        [expr {3 + $k + $e + $n}] $k $e $n]
}

add_interface clock clock end
set_interface_property clock ENABLED true
add_interface_port clock clk clk Input 1

add_interface reset reset end
set_interface_property reset associatedClock clock
set_interface_property reset synchronousEdges BOTH
set_interface_property reset ENABLED true
add_interface_port reset reset_n reset_n Input 1

# uart_irq: the 16550s' irq_sender interfaces, 0 COM1 and 1 COM2.
add_interface uart_irq interrupt receiver
set_interface_property uart_irq associatedClock clock
set_interface_property uart_irq associatedReset reset
set_interface_property uart_irq irqScheme individualRequests
add_interface_port uart_irq uart_irq irq Input 2

# mbox: the SIO mailbox's host_irq conduit.
add_interface mbox conduit end
set_interface_property mbox associatedClock clock
set_interface_property mbox associatedReset reset
add_interface_port mbox mbox_irq irq Input 1

# sio_routes: sio_config's irq_routes (LDN enable, 0x70 IRQ, 0x71 type).
add_interface sio_routes conduit end
set_interface_property sio_routes associatedClock clock
set_interface_property sio_routes associatedReset reset
foreach {dev} {com1 com2 mbox} {
    add_interface_port sio_routes rt_${dev}_en ${dev}_en Input 1
    add_interface_port sio_routes rt_${dev}_irq ${dev}_irq Input 4
    add_interface_port sio_routes rt_${dev}_type ${dev}_type Input 2
}

# kcs0-kcs3: kcs_mailbox host_irq conduits (KCS_PORTS of them enabled).
for {set i 0} {$i < 4} {incr i} {
    add_interface kcs$i conduit end
    set_interface_property kcs$i associatedClock clock
    set_interface_property kcs$i associatedReset reset
    add_interface_port kcs$i kcs${i}_level level Input 1
    add_interface_port kcs$i kcs${i}_en en Input 1
    add_interface_port kcs$i kcs${i}_id id Input 4
    add_interface_port kcs$i kcs${i}_edge edge Input 1
}

# ext: asynchronous level inputs (bit e is external input e).
add_interface ext conduit end
set_interface_property ext associatedClock clock
set_interface_property ext associatedReset reset
add_interface_port ext ext_irq irq Input 8

# irq_evt: to the eSPI Target's irq_evt conduit (same roles, opposite
# directions).
add_interface irq_evt conduit end
set_interface_property irq_evt associatedClock clock
set_interface_property irq_evt associatedReset reset
add_interface_port irq_evt irq_evt_valid irq_evt_valid Output 1
add_interface_port irq_evt irq_evt_index irq_evt_index Output 1
add_interface_port irq_evt irq_evt_data irq_evt_data Output 8
add_interface_port irq_evt irq_evt_ready irq_evt_ready Input 1
add_interface_port irq_evt irq_evt_hold irq_evt_hold Input 1
add_interface_port irq_evt irq_evt_resync irq_evt_resync Input 1
add_interface_port irq_evt irq_evt_lost irq_evt_lost Input 9

# csr: for the BMC.
add_interface csr avalon end
set_interface_property csr addressUnits SYMBOLS
set_interface_property csr associatedClock clock
set_interface_property csr associatedReset reset
set_interface_property csr bitsPerSymbol 8
set_interface_property csr maximumPendingReadTransactions 1
set_interface_property csr readLatency 0
set_interface_property csr ENABLED true
add_interface_port csr csr_address       address       Input  10
add_interface_port csr csr_read          read          Input  1
add_interface_port csr csr_write         write         Input  1
add_interface_port csr csr_writedata     writedata     Input  32
add_interface_port csr csr_byteenable    byteenable    Input  4
add_interface_port csr csr_readdata      readdata      Output 32
add_interface_port csr csr_waitrequest   waitrequest   Output 1
add_interface_port csr csr_readdatavalid readdatavalid Output 1

# SignalTap debug port: a fixed bit map of the IP's state and a one-clock
# pulse on its main error. See the user guide's Debug section.
add_interface debug conduit end
set_interface_property debug associatedClock clock
set_interface_property debug associatedReset reset
add_interface_port debug dbg_bus dbg_bus Output 64
add_interface_port debug dbg_trig dbg_trig Output 1
