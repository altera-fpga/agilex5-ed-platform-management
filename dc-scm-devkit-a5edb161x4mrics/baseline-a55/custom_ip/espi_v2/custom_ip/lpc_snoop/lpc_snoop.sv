`timescale 1 ps / 1 ps
`default_nettype none

// I/O write snoop (POST codes) with a FIFO per channel. See
// docs/user/lpc_snoop.md.
//
// Host side (host_*): channel 0 at byte address 0x0, channel 1 at 0x4. The
// Host I/O adapter's port80 manager sends port 0x80 to channel 0. A host
// write to an enabled channel pushes its byte into that channel's FIFO; a
// write to a full FIFO is dropped and counted. Host reads return 0xFF (a
// snoop is passive).
//
// BMC side (csr), the registers Linux aspeed-lpc-snoop.c uses:
//   HICR5  0x080 [0] EN_SNP0W, [1] ENINT_SNP0W, [2] EN_SNP1W, [3] ENINT_SNP1W
//   HICR6  0x084 [0] STR_SNP0W, [1] STR_SNP1W: set while the channel's FIFO
//                holds a byte; writing 1 acknowledges: the FIFO's oldest byte
//                moves to SNPWDR and is removed, and the bit stays set while
//                more remain
//   SNPWADR 0x090 [15:0] channel 0 port, [31:16] channel 1 port (stored;
//                DIAG reports a port other than the adapter's)
//   SNPWDR 0x094 [7:0] channel 0, [15:8] channel 1: the byte the last
//                acknowledge removed
//   HICRB  0x100 [14] ENSNP0D, [15] ENSNP1D (stored)
// The driver's interrupt handler acknowledges HICR6 and then reads SNPWDR,
// so with one byte queued this is the snoop register model it expects, and
// with more it delivers them one per interrupt, in order.
// This IP adds DIAG 0x1F0 ([15:0] channel 0 / [31:16] channel 1 dropped
// writes, saturating, write any value to clear) and DIAG2 0x1F4 ([4:0] / [12:8]
// FIFO levels, [16] / [17] SNPWADR differs from PORT0 / PORT1).
//
// irq is (STR_SNP0W & ENINT_SNP0W) | (STR_SNP1W & ENINT_SNP1W).
//
// post (conduit, for POST-code LEDs): postN_code holds the last byte the host
// wrote to channel N, and postN_strobe pulses for one clock with each write. It
// follows every write, whatever the channel enable or FIFO level, so a full
// FIFO never freezes the LEDs, and only reset_n (the BMC's reset) clears it,
// so the last code before a host hang stays visible.
module lpc_snoop #(
    parameter int unsigned        DEPTH = 16,
    parameter logic        [15:0] PORT0 = 16'h0080,
    parameter logic        [15:0] PORT1 = 16'h0000
) (
    input wire clk,
    input wire reset_n,

    input  wire  [ 2:0] host_address,
    input  wire         host_read,
    input  wire         host_write,
    input  wire  [31:0] host_writedata,
    output logic [31:0] host_readdata,
    output logic        host_waitrequest,
    output logic        host_readdatavalid,

    input  wire  [ 8:0] csr_address,
    input  wire         csr_read,
    input  wire         csr_write,
    input  wire  [31:0] csr_writedata,
    input  wire  [ 3:0] csr_byteenable,
    output logic [31:0] csr_readdata,
    output logic        csr_waitrequest,
    output logic        csr_readdatavalid,

    output logic irq,

    output logic [7:0] post0_code,
    output logic       post0_strobe,
    output logic [7:0] post1_code,
    output logic       post1_strobe,

    // SignalTap debug port (docs/user: section Debug). dbg_bus is a fixed bit map
    // of the IP's state; dbg_trig pulses for one clock on its main error.
    output logic [31:0] dbg_bus,
    output logic        dbg_trig
);

    localparam logic [8:0] HICR5 = 9'h080;
    localparam logic [8:0] HICR6 = 9'h084;
    localparam logic [8:0] SNPWADR = 9'h090;
    localparam logic [8:0] SNPWDR = 9'h094;
    localparam logic [8:0] HICRB = 9'h100;
    localparam logic [8:0] DIAG = 9'h1F0;
    localparam logic [8:0] DIAG2 = 9'h1F4;
    localparam int AW = (DEPTH > 1) ? $clog2(DEPTH) : 1;

    logic [3:0] hicr5_q;
    logic [1:0] hicrb_q;  // [15:14]
    logic [31:0] snpwadr_q;
    logic [7:0] snpwdr_q[2];
    logic [15:0] dropped_q[2];

    logic [7:0] mem[2][DEPTH];
    logic [AW-1:0] rd_ptr[2], wr_ptr[2];
    logic [AW:0] level[2];

    wire [1:0] en = {hicr5_q[2], hicr5_q[0]};
    wire [1:0] int_en = {hicr5_q[3], hicr5_q[1]};
    wire [1:0] status = {level[1] != 0, level[0] != 0};
    assign irq = |(status & int_en);

    wire ch = host_address[2];
    wire [1:0] push = {host_write && ch && en[1], host_write && !ch && en[0]};
    wire ack_wr = csr_write && csr_address == HICR6 && csr_byteenable[0];
    wire [1:0] pop = ack_wr ? (csr_writedata[1:0] & status) : 2'b00;
    // A push to a full FIFO is dropped, unless a byte leaves on the same clock.
    logic [1:0] do_push;
    always_comb begin
        for (int c = 0; c < 2; c++) do_push[c] = push[c] && (level[c] < DEPTH || pop[c]);
    end

    always_ff @(posedge clk) begin
        if (!reset_n) begin
            post0_code <= '0;
            post1_code <= '0;
            post0_strobe <= 1'b0;
            post1_strobe <= 1'b0;
        end else begin
            post0_strobe <= host_write && !ch;
            post1_strobe <= host_write && ch;
            if (host_write && !ch) post0_code <= host_writedata[7:0];
            if (host_write && ch) post1_code <= host_writedata[7:0];
        end
    end

    always_ff @(posedge clk) begin
        if (!reset_n) begin
            hicr5_q <= '0;
            hicrb_q <= '0;
            snpwadr_q <= '0;
            for (int c = 0; c < 2; c++) begin
                snpwdr_q[c] <= '0;
                dropped_q[c] <= '0;
                rd_ptr[c] <= '0;
                wr_ptr[c] <= '0;
                level[c] <= '0;
            end
        end else begin
            for (int c = 0; c < 2; c++) begin
                if (push[c] && !do_push[c] && dropped_q[c] != 16'hFFFF)
                    dropped_q[c] <= dropped_q[c] + 1'b1;
                if (do_push[c]) begin
                    mem[c][wr_ptr[c]] <= host_writedata[7:0];
                    wr_ptr[c] <= (wr_ptr[c] == AW'(DEPTH - 1)) ? '0 : wr_ptr[c] + 1'b1;
                end
                if (pop[c]) begin
                    snpwdr_q[c] <= mem[c][rd_ptr[c]];
                    rd_ptr[c] <= (rd_ptr[c] == AW'(DEPTH - 1)) ? '0 : rd_ptr[c] + 1'b1;
                end
                level[c] <= level[c] + (AW + 1)'(do_push[c]) - (AW + 1)'(pop[c]);
            end
            if (csr_write) begin
                unique case (csr_address)
                    HICR5: if (csr_byteenable[0]) hicr5_q <= csr_writedata[3:0];
                    SNPWADR:
                    for (int b = 0; b < 4; b++)
                    if (csr_byteenable[b]) snpwadr_q[8*b+:8] <= csr_writedata[8*b+:8];
                    HICRB: if (csr_byteenable[1]) hicrb_q <= csr_writedata[15:14];
                    DIAG: begin
                        dropped_q[0] <= '0;
                        dropped_q[1] <= '0;
                    end
                    default: ;
                endcase
            end
        end
    end

    // Read data one clock after the read; neither agent stalls.
    assign host_waitrequest = 1'b0;
    assign csr_waitrequest = 1'b0;

    logic [31:0] csr_rdata_next;
    always_comb begin
        csr_rdata_next = '0;
        unique case (csr_address)
            HICR5: csr_rdata_next = {28'h0, hicr5_q};
            HICR6: csr_rdata_next = {30'h0, status};
            SNPWADR: csr_rdata_next = snpwadr_q;
            SNPWDR: csr_rdata_next = {16'h0, snpwdr_q[1], snpwdr_q[0]};
            HICRB: csr_rdata_next = {16'h0, hicrb_q, 14'h0};
            DIAG: csr_rdata_next = {dropped_q[1], dropped_q[0]};
            DIAG2:
            csr_rdata_next = {
                14'h0,
                snpwadr_q[31:16] != PORT1,
                snpwadr_q[15:0] != PORT0,
                3'h0,
                5'(level[1]),
                3'h0,
                5'(level[0])
            };
            default: ;
        endcase
    end

    always_ff @(posedge clk) begin
        if (!reset_n) begin
            csr_readdata <= '0;
            csr_readdatavalid <= 1'b0;
            host_readdata <= '0;
            host_readdatavalid <= 1'b0;
        end else begin
            csr_readdatavalid <= csr_read;
            if (csr_read) csr_readdata <= csr_rdata_next;
            host_readdatavalid <= host_read;
            if (host_read) host_readdata <= 32'h0000_00FF;
        end
    end


    // ---------------------------------------------------------------------
    // SignalTap debug port. Synthesis removes it unless something taps it.
    // ---------------------------------------------------------------------
    assign dbg_bus = {7'h0, irq, int_en, en, status, 9'(level[1]), 9'(level[0])};
    always_ff @(posedge clk) begin
        if (!reset_n) begin
            dbg_trig <= 1'b0;
        end else begin
            dbg_trig <= |(push & ~do_push);
        end
    end

endmodule

`default_nettype wire
