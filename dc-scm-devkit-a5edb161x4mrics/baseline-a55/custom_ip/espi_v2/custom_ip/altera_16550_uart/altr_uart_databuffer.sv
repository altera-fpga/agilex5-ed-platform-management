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
// Parameterizable width data buffer
// Meant to be used for THR & RB
// Conceptually a 1-deep FIFO
//
`timescale 1 ps / 1 ps
module altr_uart_databuffer #(
    parameter DSIZE = 8
) (
    input                    clk,
    input                    rst_n,
    input                    s_rst,  //Sync Reset - when Mode is disabled
    input                    put,
    input                    get,
    output logic             empty,
    input        [DSIZE-1:0] wdata,
    output logic [DSIZE-1:0] rdata
);

    //BUFFER storage
    always_ff @(posedge clk) begin
        if (put) rdata <= wdata;
    end

    //EMPTY Indicator
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) empty <= 1;
        else begin
            empty <= s_rst ? 1 : put ? 0 : get ? 1 : empty;
        end

    end

endmodule : altr_uart_databuffer
`ifdef QUESTA_INTEL_OEM
`pragma
`endif
