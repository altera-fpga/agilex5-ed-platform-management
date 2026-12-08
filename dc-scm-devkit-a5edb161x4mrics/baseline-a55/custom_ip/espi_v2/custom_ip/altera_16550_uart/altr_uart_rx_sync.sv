// (C) 2001-2026 Altera Corporation. All rights reserved.
// Your use of Altera Corporation's design tools, logic functions and other 
// software and tools, and its AMPP partner logic functions, and any output 
// files from any of the foregoing (including device programming or simulation 
// files), and any associated documentation or information are expressly subject 
// to the terms and conditions of the Altera Program License Subscription 
// Agreement, Altera IP License Agreement, or other applicable 
// license agreement, including, without limitation, that your use is for the 
// sole purpose of programming logic devices manufactured by Altera and sold by 
// Altera or its authorized distributors.  Please refer to the applicable 
// agreement for further details.


//
//Synchronize all signals
//coming from outside the chip
//
`timescale 1 ps / 1 ps
module altr_uart_rx_sync (
    input clk,
    input rst_n,

    input sin,
    input cts_n,
    input dsr_n,
    input dcd_n,
    input ri_n,

    output sin_i_pre,
    output cts_i_n,
    output dsr_i_n,
    output dcd_i_n,
    output ri_i_n
);

    altr_uart_dsync #(
        .RESET(1'b0)
    ) sin_sync (
        .datain (sin),
        .dataout(sin_i_pre),
        .*
    );

    altr_uart_dsync #(
        .RESET(1'b1)
    ) cts_sync (
        .datain (cts_n),
        .dataout(cts_i_n),
        .*
    );

    altr_uart_dsync #(
        .RESET(1'b1)
    ) dsr_sync (
        .datain (dsr_n),
        .dataout(dsr_i_n),
        .*
    );

    altr_uart_dsync #(
        .RESET(1'b1)
    ) dcd_sync (
        .datain (dcd_n),
        .dataout(dcd_i_n),
        .*
    );

    altr_uart_dsync #(
        .RESET(1'b1)
    ) ri_sync (
        .datain (ri_n),
        .dataout(ri_i_n),
        .*
    );

endmodule : altr_uart_rx_sync
`ifdef QUESTA_INTEL_OEM
`pragma
`endif
