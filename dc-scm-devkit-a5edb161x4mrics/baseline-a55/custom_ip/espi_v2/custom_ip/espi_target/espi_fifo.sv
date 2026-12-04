`timescale 1 ps / 1 ps
`default_nettype none

module espi_fifo #(
    parameter DSIZE  = 8,
    parameter DEPTH  = 4,
    parameter WIDTHU = 4,
    parameter FAMILY = "ARRIA V"
) (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               put,
    input  wire               get,
    input  wire  [ DSIZE-1:0] wdata,
    output logic              full,
    output logic              empty,
    output logic [WIDTHU-1:0] usedw,
    output logic [ DSIZE-1:0] rdata
);


    logic [WIDTHU-1:0] usedw_c;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            usedw <= {WIDTHU{1'b0}};
        end else begin
            usedw <= usedw_c;
        end
    end

    scfifo scfifo_component (
        .clock(clk),
        .wrreq(put),
        .rdreq(get),
        .aclr (1'b0),
        .sclr (~rst_n),
        .data (wdata),
        .q    (rdata),
        .usedw(usedw_c),
        .full (full),
        .empty(empty)
    );
    defparam scfifo_component.lpm_width = DSIZE, scfifo_component.lpm_widthu = WIDTHU,
        scfifo_component.intended_device_family = FAMILY, scfifo_component.ram_block_type = "AUTO",
        scfifo_component.lpm_numwords = DEPTH, scfifo_component.lpm_showahead = "OFF",
        scfifo_component.add_ram_output_register = "OFF";
endmodule

`default_nettype wire
