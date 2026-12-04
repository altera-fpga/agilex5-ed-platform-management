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
//Generic bit timer
//Counts 16 baud clocks
//Works for both tx and rx
//
`timescale 1 ps / 1 ps
module altr_uart_bit_timer (
    //Clock and Reset
    input clk,
    input rst_n,
    input baud_clken,

    //Increment control
    input inc,
    input s_rst,

    //Timer output
    output logic [3:0] bit_timer

);

    logic [3:0] bit_timer_nxt;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) bit_timer <= '0;
        else if (baud_clken) bit_timer <= bit_timer_nxt;
    end

    always_comb begin
        if (s_rst) bit_timer_nxt = '0;
        else if (inc) bit_timer_nxt = bit_timer + 4'h1;
        else bit_timer_nxt = bit_timer;
    end

endmodule : altr_uart_bit_timer
`ifdef QUESTA_INTEL_OEM
`pragma
`endif
