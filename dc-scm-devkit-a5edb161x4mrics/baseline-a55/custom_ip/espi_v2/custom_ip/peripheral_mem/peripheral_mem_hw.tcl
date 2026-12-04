package require -exact qsys 16.1

set_module_property NAME peripheral_mem
set_module_property VERSION 1.0
set_module_property DISPLAY_NAME "OmniMC Peripheral Memory Responder"
set_module_property DESCRIPTION "H08: answers the eSPI Target's short memory cycles in a host memory window (Avenue City absence personality: reads zero, writes ignored), with diagnostic counters. See docs/user/peripheral_mem.md."
set_module_property GROUP "Interface Protocols/Serial"
set_module_property AUTHOR "Altera"
set_module_property SUPPORTED_DEVICE_FAMILIES {"Agilex 5" "Agilex 3" "Agilex 7"}
set_module_property INSTANTIATE_IN_SYSTEM_MODULE true
set_module_property EDITABLE true

add_fileset synthesis_fileset QUARTUS_SYNTH proc_add_synth_file
set_fileset_property synthesis_fileset TOP_LEVEL peripheral_mem
add_fileset sim_verilog_fileset SIM_VERILOG proc_add_synth_file
set_fileset_property sim_verilog_fileset TOP_LEVEL peripheral_mem

proc proc_add_synth_file {entity_name} {
    add_fileset_file espi_avmm_axil.sv SYSTEM_VERILOG PATH "../espi_common/espi_avmm_axil.sv"
    add_fileset_file peripheral_mem_csr.sv SYSTEM_VERILOG PATH "peripheral_mem_csr.sv"
    add_fileset_file peripheral_mem.sv SYSTEM_VERILOG PATH "peripheral_mem.sv"
}

set_module_property ELABORATION_CALLBACK elaboration

add_parameter HOST_BASE STD_LOGIC_VECTOR 4135649280
set_parameter_property HOST_BASE DISPLAY_NAME "Host window base"
set_parameter_property HOST_BASE DISPLAY_HINT hexadecimal
set_parameter_property HOST_BASE WIDTH 32
set_parameter_property HOST_BASE HDL_PARAMETER true
set_parameter_property HOST_BASE DESCRIPTION "Host physical address of the window (0xF6810000 for Birch Stream/Avenue City), word aligned. The eSPI Target passes the host address unchanged."

add_parameter SPAN INTEGER 65536
set_parameter_property SPAN DISPLAY_NAME "Host window size"
set_parameter_property SPAN UNITS Bytes
set_parameter_property SPAN ALLOWED_RANGES 1:2147483647
set_parameter_property SPAN HDL_PARAMETER true
set_parameter_property SPAN DESCRIPTION "Bytes in the window (64 KiB for Birch Stream/Avenue City), a multiple of 4. Accesses outside it get a DECODEERROR response."

add_parameter LATENCY INTEGER 1
set_parameter_property LATENCY DISPLAY_NAME "Response latency"
set_parameter_property LATENCY UNITS Cycles
set_parameter_property LATENCY ALLOWED_RANGES 1:255
set_parameter_property LATENCY HDL_PARAMETER true
set_parameter_property LATENCY DESCRIPTION "Clocks from an accepted access to its response."

proc elaboration {} {
    set base [expr {[get_parameter_value HOST_BASE] & 0xFFFFFFFF}]
    set span [get_parameter_value SPAN]
    # The window is decoded on Avalon word addresses (the Target aligns the
    # address down and puts the bytes in byteenable), so it must be whole
    # words.
    if {($base % 4) != 0 || ($span % 4) != 0} {
        send_message Error [format "HOST_BASE 0x%08X and SPAN %d must both be multiples of 4 bytes" $base $span]
    }
    if {$base + $span > 0x100000000} {
        send_message Error [format "The window 0x%08X + 0x%X runs past 4 GiB" $base $span]
    }
    send_message Info [format "Window 0x%08X-0x%08X" $base [expr {$base + $span - 1}]]
}

add_interface clock clock end
set_interface_property clock ENABLED true
add_interface_port clock clk clk Input 1

add_interface reset reset end
set_interface_property reset associatedClock clock
set_interface_property reset synchronousEdges BOTH
set_interface_property reset ENABLED true
add_interface_port reset reset_n reset_n Input 1

# mem: the Target's pc_mem, addressed by the host physical address (4 GiB).
add_interface mem avalon end
set_interface_property mem addressUnits SYMBOLS
set_interface_property mem associatedClock clock
set_interface_property mem associatedReset reset
set_interface_property mem bitsPerSymbol 8
set_interface_property mem maximumPendingReadTransactions 1
set_interface_property mem maximumPendingWriteTransactions 1
set_interface_property mem readLatency 0
set_interface_property mem ENABLED true
add_interface_port mem mem_address            address            Input  32
add_interface_port mem mem_read               read               Input  1
add_interface_port mem mem_write              write              Input  1
add_interface_port mem mem_writedata          writedata          Input  32
add_interface_port mem mem_byteenable         byteenable         Input  4
add_interface_port mem mem_readdata           readdata           Output 32
add_interface_port mem mem_waitrequest        waitrequest        Output 1
add_interface_port mem mem_readdatavalid      readdatavalid      Output 1
add_interface_port mem mem_response           response           Output 2
add_interface_port mem mem_writeresponsevalid writeresponsevalid Output 1

# csr: counters and the window, for the BMC.
add_interface csr avalon end
set_interface_property csr addressUnits SYMBOLS
set_interface_property csr associatedClock clock
set_interface_property csr associatedReset reset
set_interface_property csr bitsPerSymbol 8
set_interface_property csr maximumPendingReadTransactions 1
set_interface_property csr readLatency 0
set_interface_property csr ENABLED true
add_interface_port csr csr_address       address       Input  7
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
add_interface_port debug dbg_bus dbg_bus Output 48
add_interface_port debug dbg_trig dbg_trig Output 1
