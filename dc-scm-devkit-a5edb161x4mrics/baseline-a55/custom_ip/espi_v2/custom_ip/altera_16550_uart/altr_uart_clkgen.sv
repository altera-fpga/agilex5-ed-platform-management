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
//Baud clock enable generator
//
`timescale 1 ps / 1 ps
module altr_uart_clkgen #(
    // clk frequency. baud_clken is generated from this clock.
    parameter int CLOCK_HZ          = 100_000_000,
    // Legacy COM1 reference. Divisor 1 is UART_REF_CLOCK_HZ/16 baud,
    // so 1_843_200 Hz makes the Avenue City divisor of 1 equal 115200 baud.
    parameter int UART_REF_CLOCK_HZ = 1_843_200
) (
    //Clocks and Reset
    input clk,
    input rst_n,

    //DLH CSR Interface
    input              dlh_write_access,
    input        [7:0] dlh_write_data,
    output logic [7:0] dlh,

    //DLL CSR Interface
    input              dll_write_access,
    input        [7:0] dll_write_data,
    output logic [7:0] dll,

    //DLAB input
    input lcr_dlab,

    //baud_clk enable output
    output logic baud_clken
);

    logic [63:0] phase;
    logic [15:0] divisor;
    logic [63:0] span;
    logic [63:0] phase_sum;

    //DLH Register
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) dlh <= '0;
        else if (dlh_write_access) dlh <= dlh_write_data;
    end

    //DLL Register
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) dll <= 0;
        else if (dll_write_access) dll <= dll_write_data;
    end

    //------------------------------------------------------------------------------
    // Baud enable. The host-visible divisor is unchanged. One baud_clken is
    // produced at UART_REF_CLOCK_HZ/divisor, so the 16x bit timer yields
    // UART_REF_CLOCK_HZ/(16*divisor). DLAB or a zero divisor holds the phase.
    //------------------------------------------------------------------------------

    assign divisor = {dlh, dll};
    assign span = 64'(CLOCK_HZ) * 64'(divisor);
    assign phase_sum = phase + 64'(UART_REF_CLOCK_HZ);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            phase <= '0;
            baud_clken <= 1'b0;
        end else if (lcr_dlab || (divisor == 16'h0000)) begin
            phase <= '0;
            baud_clken <= 1'b0;
        end else if (phase_sum >= span) begin
            phase <= phase_sum - span;
            baud_clken <= 1'b1;
        end else begin
            phase <= phase_sum;
            baud_clken <= 1'b0;
        end
    end

endmodule : altr_uart_clkgen
`ifdef QUESTA_INTEL_OEM
`pragma
`endif
