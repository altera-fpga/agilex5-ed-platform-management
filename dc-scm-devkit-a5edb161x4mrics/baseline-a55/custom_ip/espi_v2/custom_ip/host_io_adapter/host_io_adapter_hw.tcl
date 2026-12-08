package require -exact qsys 16.1

set_module_property NAME host_io_adapter
set_module_property VERSION 1.1
set_module_property DISPLAY_NAME "OmniMC Host I/O Adapter"
set_module_property DESCRIPTION "Routes host x86 I/O ports from the eSPI Target to one Avalon-MM manager per enabled endpoint (COM1, COM2, KCS, SIO, notification). See docs/user/host_io_adapter.md."
set_module_property GROUP "Interface Protocols/Serial"
set_module_property AUTHOR "Altera"
set_module_property SUPPORTED_DEVICE_FAMILIES {"Agilex 5" "Agilex 3" "Agilex 7"}
set_module_property INSTANTIATE_IN_SYSTEM_MODULE true
set_module_property EDITABLE true

add_fileset synthesis_fileset QUARTUS_SYNTH proc_add_synth_file
set_fileset_property synthesis_fileset TOP_LEVEL host_io_adapter
add_fileset sim_verilog_fileset SIM_VERILOG proc_add_synth_file
set_fileset_property sim_verilog_fileset TOP_LEVEL host_io_adapter

proc proc_add_synth_file {entity_name} {
    add_fileset_file espi_avmm_axil.sv SYSTEM_VERILOG PATH "../espi_common/espi_avmm_axil.sv"
    add_fileset_file host_io_adapter_csr.sv SYSTEM_VERILOG PATH "host_io_adapter_csr.sv"
    add_fileset_file host_io_adapter.sv SYSTEM_VERILOG PATH "host_io_adapter.sv"
}

set_module_property ELABORATION_CALLBACK elaboration

# Fixed Phase 2 endpoints (docs/OmniMC-eSPI-System-Specification.md 3.3).
# Relocation is the Phase 3 routing table in csr, not a GUI option.
add_display_item "" Endpoints GROUP
# Each row: parameter, label, description, default, editable. An endpoint
# whose IP does not exist yet is shown but cannot be enabled (ENABLED false).
foreach {p label desc def editable} {
    COM1_EN   "COM1 (0x3F8-0x3FF)" "Route x86 ports 0x3F8-0x3FF to the com1 manager (16550 register n at 4*n)." 1 1
    COM2_EN   "COM2 (0x2F8-0x2FF)" "Route x86 ports 0x2F8-0x2FF to the com2 manager (16550 register n at 4*n)." 1 1
    KCS_EN    "IPMI KCS (0xCA2-0xCA3)" "Route 0xCA2 (data) and 0xCA3 (command/status) to the kcs manager at 0x0 and 0x4." 0 1
    SIO_EN    "SIO configuration (0x2E-0x2F)" "Route 0x2E (index) and 0x2F (data) to the sio manager at 0x0 and 0x4. With it, COM1, COM2 and the mailbox follow the bases and enables published on sio_resources." 0 1
    MBOX_EN   "SIO mailbox (0x600-0x62F)" "Route the Super I/O mailbox (LDN 0x0E base + 0x00-0x2F, 0x600 by default) to the mbox manager, register k at k (connect an sio_mailbox). With SIO_EN it follows LDN 0x0E's base and enable." 0 1
    PORT80_EN "Port 80 POST codes (0x80)" "Route writes to port 0x80 to the port80 manager at 0x0 (connect an lpc_snoop). Reads return what the endpoint returns (0xFF from lpc_snoop)." 0 1
} {
    add_parameter $p BOOLEAN $def
    set_parameter_property $p DISPLAY_NAME $label
    set_parameter_property $p DESCRIPTION "$desc A disabled endpoint's ports read 0xFF, drop writes and count in UNMAPPED_COUNT."
    set_parameter_property $p HDL_PARAMETER true
    set_parameter_property $p ENABLED $editable
    add_display_item Endpoints $p PARAMETER
}

add_parameter SIO_PORT INTEGER 46
set_parameter_property SIO_PORT DISPLAY_NAME "SIO configuration port"
set_parameter_property SIO_PORT DISPLAY_HINT hexadecimal
set_parameter_property SIO_PORT ALLOWED_RANGES {46:0x2E 78:0x4E}
set_parameter_property SIO_PORT HDL_PARAMETER true
set_parameter_property SIO_PORT DESCRIPTION "Index port of the Super I/O configuration endpoint; the data port is the next one."
add_display_item Endpoints SIO_PORT PARAMETER

proc elaboration {} {
    set n 0
    foreach {p iface} {COM1_EN com1 COM2_EN com2 KCS_EN kcs SIO_EN sio MBOX_EN mbox PORT80_EN port80} {
        set on [expr {[get_parameter_value $p] ? 1 : 0}]
        set_interface_property $iface ENABLED $on
        incr n $on
    }
    set sio [expr {[get_parameter_value SIO_EN] ? 1 : 0}]
    set_interface_property sio_resources ENABLED $sio
    set_parameter_property SIO_PORT ENABLED $sio
    if {$n == 0} {
        send_message Warning "No endpoint is enabled: every host I/O port is unmapped"
    }
}

add_interface clock clock end
set_interface_property clock ENABLED true
add_interface_port clock clk clk Input 1

add_interface reset reset end
set_interface_property reset associatedClock clock
set_interface_property reset synchronousEdges BOTH
set_interface_property reset ENABLED true
add_interface_port reset reset_n reset_n Input 1

add_interface host_adapter conduit end
set_interface_property host_adapter associatedClock clock
set_interface_property host_adapter associatedReset reset
set_interface_property host_adapter ENABLED true
add_interface_port host_adapter host_adapter_address       address       Input  16
add_interface_port host_adapter host_adapter_read          read          Input  1
add_interface_port host_adapter host_adapter_write         write         Input  1
add_interface_port host_adapter host_adapter_writedata     writedata     Input  32
add_interface_port host_adapter host_adapter_readdata      readdata      Output 32
add_interface_port host_adapter host_adapter_waitrequest   waitrequest   Output 1
add_interface_port host_adapter host_adapter_readdatavalid readdatavalid Output 1

# One Avalon-MM manager per endpoint. A disabled endpoint's interface is
# disabled in elaboration (its inputs are terminated) and its host ports are
# unmapped.
proc add_endpoint {name addr_w} {
    add_interface $name avalon start
    set_interface_property $name associatedClock clock
    set_interface_property $name associatedReset reset
    set_interface_property $name addressUnits SYMBOLS
    set_interface_property $name bitsPerSymbol 8
    set_interface_property $name burstOnBurstBoundariesOnly false
    set_interface_property $name doStreamReads false
    set_interface_property $name doStreamWrites false
    set_interface_property $name linewrapBursts false
    set_interface_property $name ENABLED true
    add_interface_port $name ${name}_address address Output $addr_w
    add_interface_port $name ${name}_read read Output 1
    add_interface_port $name ${name}_write write Output 1
    add_interface_port $name ${name}_writedata writedata Output 32
    add_interface_port $name ${name}_byteenable byteenable Output 4
    add_interface_port $name ${name}_readdata readdata Input 32
    add_interface_port $name ${name}_waitrequest waitrequest Input 1
    add_interface_port $name ${name}_readdatavalid readdatavalid Input 1
}

add_endpoint com1 9
add_endpoint com2 9
add_endpoint kcs 3
add_endpoint sio 3
add_endpoint mbox 6
add_endpoint port80 3

# Super I/O logical-device resources, from sio_config (SIO_EN only).
add_interface sio_resources conduit end
set_interface_property sio_resources associatedClock clock
set_interface_property sio_resources associatedReset reset
set_interface_property sio_resources ENABLED true
foreach {dev} {com1 com2 mbox} {
    add_interface_port sio_resources sio_${dev}_en ${dev}_en Input 1
    add_interface_port sio_resources sio_${dev}_base ${dev}_base Input 16
    add_interface_port sio_resources sio_${dev}_irq ${dev}_irq Input 4
}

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
add_interface_port csr csr_waitrequest waitrequest Output 1
add_interface_port csr csr_readdata readdata Output 32
add_interface_port csr csr_readdatavalid readdatavalid Output 1

# SignalTap debug port: a fixed bit map of the IP's state and a one-clock
# pulse on its main error. See the user guide's Debug section.
add_interface debug conduit end
set_interface_property debug associatedClock clock
set_interface_property debug associatedReset reset
add_interface_port debug dbg_bus dbg_bus Output 32
add_interface_port debug dbg_trig dbg_trig Output 1
