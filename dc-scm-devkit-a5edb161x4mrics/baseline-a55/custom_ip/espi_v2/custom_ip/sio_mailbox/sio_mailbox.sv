`timescale 1 ps / 1 ps
`default_nettype none

// Super I/O mailbox (LDN 0x0E): 32 data registers shared by the host and the
// BMC, with per-register status, a doorbell each way, flow control on data
// registers 0-7, and per-register interrupt enables. See
// docs/user/sio_mailbox.md.
//
// Host side (host_*, byte addresses through the Host I/O adapter's mbox
// manager, at the LDN 0x0E base):
//   0x00-0x1F DR n     data, read/write; a write sets STR bit n
//   0x20-0x23 STR      status bits [7:0] .. [31:24], write 1 to clear
//   0x24      BCR      read-only view: [7] host-to-BMC doorbell, [1] its mask
//   0x25      HCR      [7] BMC-to-host doorbell (write 1 to clear), [1] its
//                      mask, [0] write 1 to ring the BMC (sets BCR[7])
//   0x26      FCR1     read-only: flow control enabled for DR 0-7
//   0x27      FCR2     read-only: DR 0-7 waiting for the BMC's acknowledge
//   0x28-0x2B BIE      read-only view of the BMC interrupt enables
//   0x2C-0x2F HIE      host interrupt enables, read/write
// Other host addresses read 0xFF and ignore writes.
//
// BMC side (csr), the aspeed-lpc-mbox register layout (offset = 4 x the host
// offset):
//   0x00-0x7C DR n     [7:0] data; a write sets STR bit n
//   0x80      STR0     [7:0] status 7:0 (write 1 to clear), [31:8] status
//                      31:8 (read-only)
//   0x84-0x8C STR1-3   [7:0] status 15:8 / 23:16 / 31:24, write 1 to clear
//   0x90      BCR      [15] HCR[7], [9] HCR[1] (read-only); [7] host-to-BMC
//                      doorbell (write 1 to clear), [1] its mask, [0] write 1
//                      to ring the host (sets HCR[7])
//   0x94      HCR      read-only view: [7], [1]
//   0x98      FCR1     [7:0] flow control enable for DR 0-7
//   0x9C      FCR2     [7:0] write 1 to acknowledge DR n; reads the waiting
//                      bits
//   0xA0      BIE0     [7:0] BMC interrupt enables 7:0, [31:8] 31:8
//                      (read-only)
//   0xA4-0xAC BIE1-3   [7:0] BMC interrupt enables 15:8 / 23:16 / 31:24
//   0xB0      HIE0     read-only: [31:0] host interrupt enables
//   0xB4-0xBC HIE1-3   read-only: [7:0]
//   0x100-0x17C CAP n  (this IP) read-only capture of DR n: [8] STR bit n,
//                      [7:0] DR n. The read clears STR bit n on the same
//                      clock, so the byte returned and the status cleared
//                      always match; a host write that lands later (or on
//                      that clock: a set beats a clear) stays pending
//   0x1F0     DIAG     (this IP) [15:0] host DR writes dropped by flow control,
//                      saturating; write any value to clear
//
// Flow control: with FCR1 bit n set (n < 8), a host write to DR n is accepted
// only while DR n is not waiting; it then waits until the BMC writes 1 to
// FCR2 bit n. A host write while waiting is dropped and counted in DIAG.
//
// irq (to the BMC) = |(STR & BIE) | (BCR[7] & !BCR[1]).
// host_irq         = |(STR & HIE) | (HCR[7] & !HCR[1]); level, for an IRQ
//                    mapper (SerIRQ is not generated here).
// On a same-clock write from both sides, the BMC's data wins, both set STR,
// and a status clear loses to a status set.
module sio_mailbox (
    input wire clk,
    input wire reset_n,

    input  wire  [ 5:0] host_address,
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
    output logic host_irq,

    // SignalTap debug port (docs/user: section Debug). dbg_bus is a fixed bit map
    // of the IP's state; dbg_trig pulses for one clock on its main error.
    output logic [47:0] dbg_bus,
    output logic        dbg_trig
);

    logic [7:0] dr[32];
    logic [31:0] str_q, bie_q, hie_q;
    logic bcr_status, bcr_mask, hcr_status, hcr_mask;
    logic [7:0] fcr1_q, fc_wait;
    logic [15:0] fc_dropped;

    assign irq = |(str_q & bie_q) | (bcr_status & !bcr_mask);
    assign host_irq = |(str_q & hie_q) | (hcr_status & !hcr_mask);

    wire [7:0] hb = host_writedata[7:0];
    wire [7:0] cb = csr_writedata[7:0];
    wire c_wr0 = csr_write && csr_byteenable[0];

    // Host decode.
    wire h_dr = host_address < 6'h20;
    wire [4:0] h_n = host_address[4:0];
    wire h_fc = h_n < 5'd8 && fcr1_q[h_n[2:0]];
    wire h_dr_wr = host_write && h_dr && !(h_fc && fc_wait[h_n[2:0]]);
    wire h_dr_drop = host_write && h_dr && h_fc && fc_wait[h_n[2:0]];

    // BMC decode: DR n at 4n.
    wire c_dr = csr_address < 9'h080 && csr_address[1:0] == 2'b00;
    wire [4:0] c_n = csr_address[6:2];
    wire c_dr_wr = c_wr0 && c_dr;
    // CAP n at 0x100 + 4n: capture-and-acknowledge.
    wire c_cap = csr_address[8:7] == 2'b10 && csr_address[1:0] == 2'b00;
    wire c_cap_rd = csr_read && c_cap;

    // Status: write-1-to-clear from either side, set by a DR write from
    // either side; a set wins.
    logic [31:0] str_clr, str_set;
    always_comb begin
        str_clr = '0;
        str_set = '0;
        if (host_write && host_address[5:2] == 4'h8)  // 0x20-0x23
            str_clr[8*host_address[1:0]+:8] = hb;
        if (c_wr0 && csr_address[8:4] == 5'h08 && csr_address[1:0] == 2'b00)  // 0x80-0x8C
            str_clr[8*csr_address[3:2]+:8] |= cb;
        if (c_cap_rd) str_clr[c_n] = 1'b1;
        if (h_dr_wr) str_set[h_n] = 1'b1;
        if (c_dr_wr) str_set[c_n] = 1'b1;
    end

    always_ff @(posedge clk) begin
        if (!reset_n) begin
            for (int i = 0; i < 32; i++) dr[i] <= '0;
            str_q <= '0;
            bie_q <= '0;
            hie_q <= '0;
            bcr_status <= 1'b0;
            bcr_mask <= 1'b0;
            hcr_status <= 1'b0;
            hcr_mask <= 1'b0;
            fcr1_q <= '0;
            fc_wait <= '0;
            fc_dropped <= '0;
        end else begin
            str_q <= (str_q & ~str_clr) | str_set;

            // Data: the BMC wins a same-clock write to the same register.
            if (h_dr_wr) dr[h_n] <= hb;
            if (c_dr_wr) dr[c_n] <= cb;

            // Flow control.
            for (int i = 0; i < 8; i++) begin
                if (h_dr_wr && h_n == 5'(i) && fcr1_q[i]) fc_wait[i] <= 1'b1;
                else if (c_wr0 && csr_address == 9'h09C && cb[i]) fc_wait[i] <= 1'b0;
                if (!fcr1_q[i]) fc_wait[i] <= 1'b0;
            end
            if (h_dr_drop && fc_dropped != 16'hFFFF) fc_dropped <= fc_dropped + 1'b1;

            // Host control and enables.
            if (host_write) begin
                if (host_address == 6'h25) begin
                    if (hb[7]) hcr_status <= 1'b0;
                    hcr_mask <= hb[1];
                end
                if (host_address[5:2] == 4'hB) hie_q[8*host_address[1:0]+:8] <= hb;  // 0x2C-0x2F
            end

            // BMC control and enables.
            if (c_wr0) begin
                unique case (csr_address)
                    9'h090: begin
                        if (cb[7]) bcr_status <= 1'b0;
                        bcr_mask <= cb[1];
                    end
                    9'h098: fcr1_q <= cb;
                    9'h0A0, 9'h0A4, 9'h0A8, 9'h0AC: bie_q[8*csr_address[3:2]+:8] <= cb;
                    9'h1F0: fc_dropped <= '0;
                    default: ;
                endcase
            end

            // Doorbells: a ring wins a same-clock clear.
            if (host_write && host_address == 6'h25 && hb[0]) bcr_status <= 1'b1;
            if (c_wr0 && csr_address == 9'h090 && cb[0]) hcr_status <= 1'b1;
        end
    end

    // Read data one clock after the read; neither agent stalls.
    assign host_waitrequest = 1'b0;
    assign csr_waitrequest = 1'b0;

    logic [7:0] h_rdata_next;
    always_comb begin
        h_rdata_next = 8'hFF;
        if (h_dr) h_rdata_next = dr[h_n];
        else begin
            unique case (host_address)
                6'h20, 6'h21, 6'h22, 6'h23: h_rdata_next = str_q[8*host_address[1:0]+:8];
                6'h24: h_rdata_next = {bcr_status, 5'h0, bcr_mask, 1'b0};
                6'h25: h_rdata_next = {hcr_status, 5'h0, hcr_mask, 1'b0};
                6'h26: h_rdata_next = fcr1_q;
                6'h27: h_rdata_next = fc_wait;
                6'h28, 6'h29, 6'h2A, 6'h2B: h_rdata_next = bie_q[8*host_address[1:0]+:8];
                6'h2C, 6'h2D, 6'h2E, 6'h2F: h_rdata_next = hie_q[8*host_address[1:0]+:8];
                default: ;
            endcase
        end
    end

    logic [31:0] c_rdata_next;
    always_comb begin
        c_rdata_next = '0;
        if (c_dr) c_rdata_next = {24'h0, dr[c_n]};
        else if (c_cap) c_rdata_next = {23'h0, str_q[c_n], dr[c_n]};
        else begin
            unique case (csr_address)
                9'h080: c_rdata_next = str_q;
                9'h084, 9'h088, 9'h08C: c_rdata_next = {24'h0, str_q[8*csr_address[3:2]+:8]};
                9'h090:
                c_rdata_next = {
                    16'h0, hcr_status, 5'h0, hcr_mask, 1'b0, bcr_status, 5'h0, bcr_mask, 1'b0
                };
                9'h094: c_rdata_next = {24'h0, hcr_status, 5'h0, hcr_mask, 1'b0};
                9'h098: c_rdata_next = {24'h0, fcr1_q};
                9'h09C: c_rdata_next = {24'h0, fc_wait};
                9'h0A0: c_rdata_next = bie_q;
                9'h0A4, 9'h0A8, 9'h0AC: c_rdata_next = {24'h0, bie_q[8*csr_address[3:2]+:8]};
                9'h0B0: c_rdata_next = hie_q;
                9'h0B4, 9'h0B8, 9'h0BC: c_rdata_next = {24'h0, hie_q[8*csr_address[3:2]+:8]};
                9'h1F0: c_rdata_next = {16'h0, fc_dropped};
                default: ;
            endcase
        end
    end

    always_ff @(posedge clk) begin
        if (!reset_n) begin
            host_readdata <= '0;
            host_readdatavalid <= 1'b0;
            csr_readdata <= '0;
            csr_readdatavalid <= 1'b0;
        end else begin
            host_readdatavalid <= host_read;
            if (host_read) host_readdata <= {24'h0, h_rdata_next};
            csr_readdatavalid <= csr_read;
            if (csr_read) csr_readdata <= c_rdata_next;
        end
    end


    // ---------------------------------------------------------------------
    // SignalTap debug port. Synthesis removes it unless something taps it.
    // ---------------------------------------------------------------------
    assign dbg_bus = {6'h0, hcr_status, bcr_status, fc_wait, str_q};
    always_ff @(posedge clk) begin
        if (!reset_n) begin
            dbg_trig <= 1'b0;
        end else begin
            dbg_trig <= h_dr_drop;
        end
    end

endmodule

`default_nettype wire
