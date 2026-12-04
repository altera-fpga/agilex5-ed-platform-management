`timescale 1 ps / 1 ps
`default_nettype none

module espi_crc_gen (
    input  wire       clk,
    input  wire       reset_n,
    input  wire [7:0] crc_data_in,
    input  wire       update_crc,
    input  wire       verify_crc,
    input  wire       flush_crc,
    output wire [7:0] crc_code_out,
    output wire       pec_mismatch
);

    logic [7:0] crc_code_gen, pec_reg;

    always_ff @(posedge clk) begin
        if (~reset_n) begin
            pec_reg <= {8{1'b0}};
        end else if (flush_crc) begin
            pec_reg <= {8{1'b0}};
        end else begin
            pec_reg <= crc_code_gen;
        end
    end

    assign crc_code_out = pec_reg;
    // CRC-8 from custom_ip/espi_common/espi_crc8_pkg.sv, shared with the Host.
    assign crc_code_gen = (update_crc) ? espi_crc8_pkg::espi_crc8(pec_reg, crc_data_in) : pec_reg;

    // PEC verification code
    assign pec_mismatch = (verify_crc) ? (crc_code_out != 0) : 1'b0;

endmodule

`default_nettype wire
