`timescale 1 ps / 1 ps
`default_nettype none

// IPMI KCS mailbox: one KCS channel between the host (through the Host I/O
// adapter's kcs manager) and the BMC (through csr). See
// docs/user/kcs_mailbox.md.
//
// Host side (host_*): data port at byte address 0x0, command/status port at
// 0x4, one byte on lane 0.
//   - a write latches the byte in IDR with C/D (0 data, 1 command) and sets
//     IBF; a write while IBF is set is an overrun: the pending byte is kept,
//     the new one is dropped and DIAG.OVERRUN is set;
//   - a data read returns ODR and clears OBF; a status read returns STR with
//     no side effect;
//   - while the channel is disabled, reads return 0xFF, writes are dropped
//     and DIAG.DISABLED_ACCESS is set.
//
// BMC side (csr): the channel's registers at the AST2600 LPC controller
// offsets that Linux kcs_bmc_aspeed.c uses (CHANNEL selects which set):
//   ch1  IDR1 0x024 ODR1 0x030 STR1 0x03C, LADR12H/L 0x01C/0x020 (LADR12AS 0)
//   ch2  IDR2 0x028 ODR2 0x034 STR2 0x040, LADR12H/L 0x01C/0x020 (LADR12AS 1)
//   ch3  IDR3 0x02C ODR3 0x038 STR3 0x044, LADR3H/L 0x014/0x018
//   ch4  IDR4 0x114 ODR4 0x118 STR4 0x11C, LADR4 0x110
// plus the channel's enable and IBF interrupt-enable bits in HICR0, HICR2,
// HICR4 and HICRB, and the host SerIRQ fields in SIRQCR0, HICR5 and HICRC
// (stored and read back; host interrupts come with the IRQ mapper). Every
// other offset below 0x1F0 reads 0 and ignores writes. 0x1F0 is this IP's
// DIAG register.
//   - an IDR read returns the byte and clears IBF;
//   - an ODR write publishes the byte and sets OBF; an ODR read does not;
//   - an STR write updates STATE [7:6], OEM [5:4] and SMS_ATN [2] only;
//     OBF [0], IBF [1] and C/D [3] are hardware's.
// Same-clock races are decided on the old IBF and OBF: a host write and an
// IDR read with IBF set is an overrun; a host data read and an ODR write
// return the old byte and leave the new one published (OBF set).
//
// irq is the level (channel enabled) & IBF-interrupt enable & IBF.
//
// host_irq_* is the host interrupt (SerIRQ, to irq_mapper), as Linux
// kcs_bmc_aspeed.c configures it: the level is OBF while the channel is
// enabled; the enable, ID and type come from the channel's fields
//   ch2  HICR5 IRQXE2 [12], SEL2IRQX [13] (1 high, 0 low), ID2IRQX [19:16]
//   ch3  HICR5 IRQXE3 [14], SEL3IRQX [15], ID3IRQX [23:20]
//   ch4  HICRC IRQXE4 [0], TY4IRQX [3:2] (0 low, 1 high, 3 rising edge),
//        ID4IRQX [7:4]
// Channel 1 has no upstream IRQ in that driver, so host_irq_en is 0. The
// virtual wire is active high whatever the type (841685 Table 15); only a
// rising-edge type changes how it is sent (host_irq_edge).
module kcs_mailbox #(
    parameter int unsigned        CHANNEL        = 3,
    parameter logic        [15:0] HOST_DATA_PORT = 16'h0CA2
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

    // Host interrupt (SerIRQ fields), to irq_mapper.
    output logic       host_irq,
    output logic       host_irq_en,
    output logic [3:0] host_irq_id,
    output logic       host_irq_edge,

    // SignalTap debug port (docs/user: section Debug). dbg_bus is a fixed bit map
    // of the IP's state; dbg_trig pulses for one clock on its main error.
    output logic [31:0] dbg_bus,
    output logic        dbg_trig
);

    // AST2600 LPC controller offsets (kcs_bmc_aspeed.c).
    localparam logic [8:0] HICR0 = 9'h000;
    localparam logic [8:0] HICR2 = 9'h008;
    localparam logic [8:0] HICR4 = 9'h010;
    localparam logic [8:0] LADR3H = 9'h014;
    localparam logic [8:0] LADR3L = 9'h018;
    localparam logic [8:0] LADR12H = 9'h01C;
    localparam logic [8:0] LADR12L = 9'h020;
    localparam logic [8:0] SIRQCR0 = 9'h070;
    localparam logic [8:0] HICR5 = 9'h080;
    localparam logic [8:0] HICRB = 9'h100;
    localparam logic [8:0] HICRC = 9'h104;
    localparam logic [8:0] LADR4 = 9'h110;
    localparam logic [8:0] LSADR12 = 9'h120;
    localparam logic [8:0] DIAG = 9'h1F0;

    localparam logic [8:0] IDR = (CHANNEL == 1) ? 9'h024 : (CHANNEL == 2) ? 9'h028 :
        (CHANNEL == 3) ? 9'h02C : 9'h114;
    localparam logic [8:0] ODR = (CHANNEL == 1) ? 9'h030 : (CHANNEL == 2) ? 9'h034 :
        (CHANNEL == 3) ? 9'h038 : 9'h118;
    localparam logic [8:0] STR = (CHANNEL == 1) ? 9'h03C : (CHANNEL == 2) ? 9'h040 :
        (CHANNEL == 3) ? 9'h044 : 9'h11C;

    // STR bits.
    localparam int OBF = 0;
    localparam int IBF = 1;
    localparam int CD = 3;
    localparam logic [7:0] STR_SW_MASK = 8'hF4;  // STATE, OEM, SMS_ATN

    logic [7:0] idr_q, odr_q, str_sw_q;
    logic ibf_q, obf_q, cd_q;
    logic [31:0] hicr0_q, hicr2_q, hicr4_q, hicr5_q, hicrb_q, hicrc_q, sirqcr0_q;
    logic [15:0] host_addr_q;  // the programmed host data port
    logic [15:0] host_status_addr_q;  // channels 1, 2 (LSADR12) and 4 (LADR4)
    logic overrun_q, disabled_access_q;

    // ---------------------------------------------------------------------
    // Channel enable and IBF interrupt enable, per channel.
    // ---------------------------------------------------------------------
    logic enabled, ibf_ie;
    always_comb begin
        unique case (CHANNEL)
            1: begin
                enabled = hicr0_q[5];
                ibf_ie = hicr2_q[1];
            end
            2: begin
                enabled = hicr0_q[6];
                ibf_ie = hicr2_q[2];
            end
            3: begin
                enabled = hicr0_q[7] && hicr4_q[2];  // LPC3E and KCSENBL
                ibf_ie = hicr2_q[3];
            end
            default: begin
                enabled = hicrb_q[0];  // LPC4E
                ibf_ie = hicrb_q[1];
            end
        endcase
    end

    wire [7:0] str_value = {str_sw_q[7:4], cd_q, str_sw_q[2], ibf_q, obf_q};
    assign irq = enabled && ibf_ie && ibf_q;
    assign host_irq = enabled && obf_q;
    always_comb begin
        unique case (CHANNEL)
            2: {host_irq_en, host_irq_id, host_irq_edge} = {hicr5_q[12], hicr5_q[19:16], 1'b0};
            3: {host_irq_en, host_irq_id, host_irq_edge} = {hicr5_q[14], hicr5_q[23:20], 1'b0};
            4:
            {host_irq_en, host_irq_id, host_irq_edge} = {
                hicrc_q[0], hicrc_q[7:4], hicrc_q[3:2] == 2'b11
            };
            default: {host_irq_en, host_irq_id, host_irq_edge} = '0;
        endcase
    end

    // ---------------------------------------------------------------------
    // Accesses this clock.
    // ---------------------------------------------------------------------
    wire host_is_cmd = host_address[2];
    wire host_wr = host_write && enabled;
    wire host_rd_data = host_read && enabled && !host_is_cmd;
    wire host_disabled_access = (host_read || host_write) && !enabled;

    wire csr_wr_odr = csr_write && csr_address == ODR && csr_byteenable[0];
    wire csr_rd_idr = csr_read && csr_address == IDR;
    wire csr_wr_str = csr_write && csr_address == STR && csr_byteenable[0];

    // LADR12H/L address channel 1 or 2, chosen by HICR4.LADR12AS.
    wire ladr12_is_mine = (CHANNEL == 1 && !hicr4_q[7]) || (CHANNEL == 2 && hicr4_q[7]);

    function automatic logic [31:0] merge(input logic [31:0] old, input logic [31:0] wdata,
                                          input logic [3:0] be);
        logic [31:0] m;
        for (int b = 0; b < 4; b++) m[8*b+:8] = be[b] ? wdata[8*b+:8] : old[8*b+:8];
        return m;
    endfunction

    // Field masks of the shared control registers this channel owns.
    localparam logic [31:0] HICR0_MASK = (CHANNEL == 1) ? 32'h20 : (CHANNEL == 2) ? 32'h40 :
        (CHANNEL == 3) ? 32'h80 : 32'h0;
    localparam logic [31:0] HICR2_MASK = (CHANNEL == 1) ? 32'h02 : (CHANNEL == 2) ? 32'h04 :
        (CHANNEL == 3) ? 32'h08 : 32'h0;
    localparam logic [31:0] HICR4_MASK = (CHANNEL == 3) ? 32'h04 :
        (CHANNEL == 1 || CHANNEL == 2) ? 32'h80 : 32'h0;
    localparam logic [31:0] SIRQCR0_MASK = (CHANNEL == 1) ? 32'h03 : 32'h0;
    localparam logic [31:0] HICR5_MASK = (CHANNEL == 2) ? 32'h000F_3000 :
        (CHANNEL == 3) ? 32'h00F0_C000 : 32'h0;
    localparam logic [31:0] HICRB_MASK = (CHANNEL == 1) ? 32'h10 : (CHANNEL == 2) ? 32'h20 :
        (CHANNEL == 4) ? 32'h03 : 32'h0;
    localparam logic [31:0] HICRC_MASK = (CHANNEL == 4) ? 32'hFF : 32'h0;

    always_ff @(posedge clk) begin
        if (!reset_n) begin
            idr_q <= '0;
            odr_q <= '0;
            str_sw_q <= '0;
            ibf_q <= 1'b0;
            obf_q <= 1'b0;
            cd_q <= 1'b0;
            hicr0_q <= '0;
            hicr2_q <= '0;
            hicr4_q <= '0;
            hicr5_q <= '0;
            hicrb_q <= '0;
            hicrc_q <= '0;
            sirqcr0_q <= '0;
            host_addr_q <= '0;
            host_status_addr_q <= '0;
            overrun_q <= 1'b0;
            disabled_access_q <= 1'b0;
        end else begin
            // Host input: decided on the old IBF.
            if (host_wr) begin
                if (ibf_q) begin
                    overrun_q <= 1'b1;
                end else begin
                    idr_q <= host_writedata[7:0];
                    cd_q <= host_is_cmd;
                end
            end
            if (host_wr && !ibf_q) ibf_q <= 1'b1;
            else if (csr_rd_idr) ibf_q <= 1'b0;

            // Host output: a new ODR write wins over the host's consume.
            if (csr_wr_odr) begin
                odr_q <= csr_writedata[7:0];
                obf_q <= 1'b1;
            end else if (host_rd_data) begin
                obf_q <= 1'b0;
            end

            if (csr_wr_str) str_sw_q <= csr_writedata[7:0] & STR_SW_MASK;
            if (host_disabled_access) disabled_access_q <= 1'b1;

            if (csr_write) begin
                unique case (csr_address)
                    HICR0: hicr0_q <= merge(hicr0_q, csr_writedata, csr_byteenable) & HICR0_MASK;
                    HICR2: hicr2_q <= merge(hicr2_q, csr_writedata, csr_byteenable) & HICR2_MASK;
                    HICR4: hicr4_q <= merge(hicr4_q, csr_writedata, csr_byteenable) & HICR4_MASK;
                    SIRQCR0:
                    sirqcr0_q <= merge(sirqcr0_q, csr_writedata, csr_byteenable) & SIRQCR0_MASK;
                    HICR5: hicr5_q <= merge(hicr5_q, csr_writedata, csr_byteenable) & HICR5_MASK;
                    HICRB: hicrb_q <= merge(hicrb_q, csr_writedata, csr_byteenable) & HICRB_MASK;
                    HICRC: hicrc_q <= merge(hicrc_q, csr_writedata, csr_byteenable) & HICRC_MASK;
                    LADR3H:
                    if (CHANNEL == 3 && csr_byteenable[0]) host_addr_q[15:8] <= csr_writedata[7:0];
                    LADR3L:
                    if (CHANNEL == 3 && csr_byteenable[0]) host_addr_q[7:0] <= csr_writedata[7:0];
                    LADR12H:
                    if (ladr12_is_mine && csr_byteenable[0])
                        host_addr_q[15:8] <= csr_writedata[7:0];
                    LADR12L:
                    if (ladr12_is_mine && csr_byteenable[0]) host_addr_q[7:0] <= csr_writedata[7:0];
                    LADR4:
                    if (CHANNEL == 4) begin
                        if (csr_byteenable[0]) host_addr_q[7:0] <= csr_writedata[7:0];
                        if (csr_byteenable[1]) host_addr_q[15:8] <= csr_writedata[15:8];
                        if (csr_byteenable[2]) host_status_addr_q[7:0] <= csr_writedata[23:16];
                        if (csr_byteenable[3]) host_status_addr_q[15:8] <= csr_writedata[31:24];
                    end
                    LSADR12:
                    if (CHANNEL == 1) begin
                        if (csr_byteenable[0]) host_status_addr_q[7:0] <= csr_writedata[7:0];
                        if (csr_byteenable[1]) host_status_addr_q[15:8] <= csr_writedata[15:8];
                    end else if (CHANNEL == 2) begin
                        if (csr_byteenable[2]) host_status_addr_q[7:0] <= csr_writedata[23:16];
                        if (csr_byteenable[3]) host_status_addr_q[15:8] <= csr_writedata[31:24];
                    end
                    DIAG: begin
                        if (csr_byteenable[0] && csr_writedata[0]) overrun_q <= host_wr && ibf_q;
                        if (csr_byteenable[0] && csr_writedata[1])
                            disabled_access_q <= host_disabled_access;
                    end
                    default: ;
                endcase
            end
        end
    end

    // ---------------------------------------------------------------------
    // Read data, one clock after the read (both agents never stall).
    // ---------------------------------------------------------------------
    assign host_waitrequest = 1'b0;
    assign csr_waitrequest = 1'b0;

    logic [31:0] csr_rdata_next;
    always_comb begin
        csr_rdata_next = '0;
        unique case (csr_address)
            IDR: csr_rdata_next = {24'h0, idr_q};
            ODR: csr_rdata_next = {24'h0, odr_q};
            STR: csr_rdata_next = {24'h0, str_value};
            HICR0: csr_rdata_next = hicr0_q;
            HICR2: csr_rdata_next = hicr2_q;
            HICR4: csr_rdata_next = hicr4_q;
            SIRQCR0: csr_rdata_next = sirqcr0_q;
            HICR5: csr_rdata_next = hicr5_q;
            HICRB: csr_rdata_next = hicrb_q;
            HICRC: csr_rdata_next = hicrc_q;
            LADR3H: if (CHANNEL == 3) csr_rdata_next = {24'h0, host_addr_q[15:8]};
            LADR3L: if (CHANNEL == 3) csr_rdata_next = {24'h0, host_addr_q[7:0]};
            LADR12H: if (ladr12_is_mine) csr_rdata_next = {24'h0, host_addr_q[15:8]};
            LADR12L: if (ladr12_is_mine) csr_rdata_next = {24'h0, host_addr_q[7:0]};
            LADR4: if (CHANNEL == 4) csr_rdata_next = {host_status_addr_q, host_addr_q};
            LSADR12:
            if (CHANNEL == 1) csr_rdata_next = {16'h0, host_status_addr_q};
            else if (CHANNEL == 2) csr_rdata_next = {host_status_addr_q, 16'h0};
            // DIAG: [0] overrun, [1] host access while disabled (both
            // write-1-to-clear), [2] the programmed host data port differs
            // from HOST_DATA_PORT (the adapter's fixed decode), [31:16] the
            // programmed host data port.
            DIAG:
            csr_rdata_next = {
                host_addr_q, 13'h0, (host_addr_q != HOST_DATA_PORT), disabled_access_q, overrun_q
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
            if (host_read) begin
                if (!enabled) host_readdata <= 32'h0000_00FF;
                else if (host_is_cmd) host_readdata <= {24'h0, str_value};
                else host_readdata <= {24'h0, odr_q};
            end
        end
    end


    // ---------------------------------------------------------------------
    // SignalTap debug port. Synthesis removes it unless something taps it.
    // ---------------------------------------------------------------------
    logic dbg_overrun_q;
    assign dbg_bus = {5'h0, disabled_access_q, overrun_q, enabled, odr_q, idr_q, str_value};
    always_ff @(posedge clk) begin
        if (!reset_n) begin
            dbg_trig <= 1'b0;
            dbg_overrun_q <= '0;
        end else begin
            dbg_trig <= overrun_q && !dbg_overrun_q;
            dbg_overrun_q <= overrun_q;
        end
    end

endmodule

`default_nettype wire
