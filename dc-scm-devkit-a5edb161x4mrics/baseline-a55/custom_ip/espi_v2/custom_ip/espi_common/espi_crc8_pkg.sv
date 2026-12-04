`timescale 1 ps / 1 ps
`default_nettype none

// eSPI CRC-8 (841685 rev 1.6): polynomial x^8 + x^2 + x + 1 (0x07), initial
// value 0, no reflection, no final XOR. Each byte is shifted in MSB first.
// The check value for the ASCII bytes "123456789" is 0xF4.
package espi_crc8_pkg;

    function automatic logic [7:0] espi_crc8(input logic [7:0] crc, input logic [7:0] data);
        logic [7:0] c;
        c = crc ^ data;
        for (int i = 0; i < 8; i++) c = c[7] ? ((c << 1) ^ 8'h07) : (c << 1);
        return c;
    endfunction

endpackage

`default_nettype wire
