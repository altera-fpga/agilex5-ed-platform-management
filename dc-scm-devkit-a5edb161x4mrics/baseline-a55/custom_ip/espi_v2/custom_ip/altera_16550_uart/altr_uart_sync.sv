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
//Synchronizer block
//
`timescale 1 ps / 1 ps
module altr_uart_dsync #(
    parameter RESET = 0
) (
    //Clock and Reset
    input        clk,
    input        rst_n,
    input        datain,
    output logic dataout
);

    localparam RESET_VAL = (RESET == 1) ? 1'b1 : 1'b0;

    logic datain_m;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) {dataout, datain_m} <= {2{RESET_VAL}};
        else {dataout, datain_m} <= {datain_m, datain};
    end

endmodule : altr_uart_dsync
`ifdef QUESTA_INTEL_OEM
`pragma
`endif
