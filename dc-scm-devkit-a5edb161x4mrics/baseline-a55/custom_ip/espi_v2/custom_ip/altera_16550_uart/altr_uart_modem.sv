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
//Modem Control and Status Block
//This block will contain purely inverters
//
`timescale 1 ps / 1 ps
module altr_uart_modem (

    input  sin_i_pre,
    output sin_i,

    input  sout_pre,
    output sout,

    input  sout_oe_pre,
    output sout_oe,

    input  cts_i_n,
    output msr_cts,
    output msr_dcts_source,

    input  dsr_i_n,
    output msr_dsr,
    output msr_ddsr_source,

    input  dcd_i_n,
    output msr_dcd,
    output msr_ddcd_source,

    input  ri_i_n,
    output msr_ri,
    output msr_teri_source,

    input  rts,
    output rts_n,

    input  mcr_dtr,
    output dtr_n,

    input  mcr_out1,
    output out1_n,

    input  mcr_out2,
    output out2_n,

    input mcr_loopback

);

    //MSR Inputs
    assign sin_i = (mcr_loopback) ? sout_pre : sin_i_pre;

    assign msr_dsr = (mcr_loopback) ? mcr_dtr : ~dsr_i_n;

    assign msr_cts = (mcr_loopback) ? rts : ~cts_i_n;

    assign msr_ri = (mcr_loopback) ? mcr_out1 : ~ri_i_n;

    assign msr_dcd = (mcr_loopback) ? mcr_out2 : ~dcd_i_n;

    //Delta of various MSR bits
    assign msr_dcts_source = msr_cts;
    assign msr_ddsr_source = msr_dsr;
    assign msr_ddcd_source = msr_dcd;
    assign msr_teri_source = msr_ri;

    //MCR Outputs
    assign sout = (mcr_loopback) ? 1'b1 : sout_pre;

    assign sout_oe = (mcr_loopback) ? 1'b0 : sout_oe_pre;

    assign dtr_n = (mcr_loopback) ? 1'b1 : ~mcr_dtr;

    assign rts_n = (mcr_loopback) ? 1'b1 : ~rts;

    assign out1_n = (mcr_loopback) ? 1'b1 : ~mcr_out1;

    assign out2_n = (mcr_loopback) ? 1'b1 : ~mcr_out2;


endmodule : altr_uart_modem
`ifdef QUESTA_INTEL_OEM
`pragma
`endif
