`timescale 1 ps / 1 ps
`default_nettype none

module clocks_and_resets (
    // FPGA fabric Clock
    input  wire fpga_clk_100,
    // External FPGA reset
    input  wire fpga_reset_n,
    // HPS to FPGA reset signal
    input  wire h2f_reset_in,
    // System clock
    output wire system_clock,
    // Synchronized system reset signal
    output wire system_reset_n
);

    // Clock and Reset
    wire system_reset;

    // fpga_clk_100 is the HPS h2f_user0_clk, already at the 100 MHz the fabric
    // needs. Deriving it through an IOPLL instead requires an HVIO I/O bank
    // that is not powered on this board, so the PLL never locks.
    assign system_clock = fpga_clk_100;

    // Generate n_initdone
    wire ninit_done;
    user_rst_clkgate u_ninit_done (.ninit_done(ninit_done));

    // Hold the fabric in reset until configuration completes and both the
    // external and HPS to FPGA resets are released
    assign system_reset = ninit_done | ~fpga_reset_n | h2f_reset_in;

    // Create a synchronized system reset signal
    // to the system clock domain
    altera_std_synchronizer #(
        .depth(3)
    ) fpga_reset_n_sync (
        .clk    (fpga_clk_100),
        .reset_n(~system_reset),
        .din    (1'b1),
        .dout   (system_reset_n)
    );

endmodule
