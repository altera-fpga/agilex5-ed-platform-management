`timescale 1 ps / 1 ps
`default_nettype none

// Super I/O configuration endpoint: the index/data configuration ports
// (through the Host I/O adapter's sio manager), with logical devices 02
// (SUART1, COM1), 03 (SUART2, COM2) and 0x0E (mailbox), and the BMC's view
// of the global scratch and software-interrupt registers. See
// docs/user/sio_config.md.
//
// Host side (host_*): index port at 0x0, data port at 0x4, one byte on lane 0.
//   - Locked: two consecutive 0xA5 writes to the index port unlock, any other
//     byte restarts the sequence; data reads return 0xFF and data writes are
//     ignored; index reads return 0xFF.
//   - Unlocked: 0xAA to the index port locks; any other byte is the index;
//     index reads return it; the data port reaches the indexed register.
//   - Indexes below 0x30 are global, 0x30 and up are banked by the LDN
//     selected at index 0x07. Unimplemented LDNs and indexes read 0x00 and
//     ignore writes.
// Globals: 07 LDN; 20 chip ID (CHIP_ID, read-only); 21 [3:0] SIO-to-BMC
// software interrupts (each rising edge raises a BMC status bit), [7:4]
// BMC-to-SIO software interrupt status (set by the BMC, write-1-to-clear by
// the host); 22-27 host-written scratch the BMC reads; 28-2F BMC-written
// scratch the host can only read.
// Banked: LDN 02/03 30 enable, 60/61 base [15:3], 70 IRQ, 71 IRQ type, F0
// clock select (stored); LDN 0E 30 enable, 60/61 base [15:6], 70, 71.
//
// Two reset domains: reset_n (BMC) resets everything; pltrst_n low (host
// platform reset, from the Target's PLTRST# virtual wire) also resets the
// lock state, index, LDN select, LDN 02/03 and LDN 0E's enable.
//
// res_* publish each LDN's enable, base and IRQ to the Host I/O adapter,
// which decodes COM1, COM2 and the mailbox at the programmed bases.
//
// BMC side (csr), this IP's register map: HICRB 0x100 [11:8] enable
// the SIO-to-BMC interrupt per index 0x21 bit; HISR0 0x108 [3:0] raise the
// BMC-to-SIO interrupts (index 0x21 [7:4]); HISR1 0x10C [7:4] status of the
// SIO-to-BMC interrupts (write-1-to-clear), [3:0] index 0x21 [3:0]; SCR0SIO
// 0x170 / SCR1SIO 0x174 indexes 28-2B / 2C-2F (read/write); SCR2SIO 0x178
// indexes 21-24 and SCR3SIO 0x17C indexes 25-27 with the SUART enables at
// [27:26] (read-only). 0x1F0-0x1FC are this IP's state and LDN mirrors.
// irq is the level of any enabled SIO-to-BMC status bit.
module sio_config #(
    parameter logic [7:0] CHIP_ID     = 8'h00,
    parameter logic [7:0] SCR28_RESET = 8'h00,
    // LDN 02 (SUART1) reset values.
    parameter logic [7:0] LDN2_30     = 8'h00,
    parameter logic [7:0] LDN2_60     = 8'h03,
    parameter logic [7:0] LDN2_61     = 8'hF8,
    parameter logic [7:0] LDN2_70     = 8'h04,
    parameter logic [7:0] LDN2_71     = 8'h02,
    // LDN 03 (SUART2) reset values.
    parameter logic [7:0] LDN3_30     = 8'h00,
    parameter logic [7:0] LDN3_60     = 8'h02,
    parameter logic [7:0] LDN3_61     = 8'hF8,
    parameter logic [7:0] LDN3_70     = 8'h03,
    parameter logic [7:0] LDN3_71     = 8'h02,
    // LDN 0E (mailbox) reset values.
    parameter logic [7:0] LDNE_30     = 8'h00,
    parameter logic [7:0] LDNE_60     = 8'h0C,
    parameter logic [7:0] LDNE_61     = 8'hC0,
    parameter logic [7:0] LDNE_70     = 8'h09,
    parameter logic [7:0] LDNE_71     = 8'h01
) (
    input wire clk,
    input wire reset_n,
    input wire pltrst_n,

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

    output logic        res_com1_en,
    output logic [15:0] res_com1_base,
    output logic [ 3:0] res_com1_irq,
    output logic        res_com2_en,
    output logic [15:0] res_com2_base,
    output logic [ 3:0] res_com2_irq,
    output logic        res_mbox_en,
    output logic [15:0] res_mbox_base,
    output logic [ 3:0] res_mbox_irq,

    // IRQ routes, to irq_mapper: each LDN's enable (0x30[0]), IRQ (0x70[3:0])
    // and IRQ type (0x71[1:0]: 00 BIOS setting in eSPI mode, 01 low level,
    // 10 rising edge, 11 high level, as on the AST2600).
    output logic       rt_com1_en,
    output logic [3:0] rt_com1_irq,
    output logic [1:0] rt_com1_type,
    output logic       rt_com2_en,
    output logic [3:0] rt_com2_irq,
    output logic [1:0] rt_com2_type,
    output logic       rt_mbox_en,
    output logic [3:0] rt_mbox_irq,
    output logic [1:0] rt_mbox_type,

    // SignalTap debug port (docs/user: section Debug). dbg_bus is a fixed bit map
    // of the IP's state; dbg_trig pulses for one clock on its main error.
    output logic [15:0] dbg_bus,
    output logic        dbg_trig
);

    localparam logic [8:0] HICRB = 9'h100;
    localparam logic [8:0] HISR0 = 9'h108;
    localparam logic [8:0] HISR1 = 9'h10C;
    localparam logic [8:0] SCR0SIO = 9'h170;
    localparam logic [8:0] SCR1SIO = 9'h174;
    localparam logic [8:0] SCR2SIO = 9'h178;
    localparam logic [8:0] SCR3SIO = 9'h17C;
    localparam logic [8:0] STATE = 9'h1F0;
    localparam logic [8:0] LDN2_MIRROR = 9'h1F4;
    localparam logic [8:0] LDN3_MIRROR = 9'h1F8;
    localparam logic [8:0] LDNE_MIRROR = 9'h1FC;

    typedef enum logic [1:0] {
        LOCKED,
        UNLOCK1,
        UNLOCKED
    } lock_t;

    // Platform-reset domain.
    lock_t lock_q;
    logic [7:0] index_q;
    logic [3:0] ldn_q;
    logic [7:0] l2_30, l2_60, l2_61, l2_70, l2_71, l2_f0;
    logic [7:0] l3_30, l3_60, l3_61, l3_70, l3_71, l3_f0;
    logic [7:0] le_30;
    // BMC-reset domain.
    logic [7:0] le_60, le_61, le_70, le_71;
    logic [3:0] sio2bmc_q;  // index 21 [3:0]
    logic [3:0] bmc2sio_status_q;  // index 21 [7:4]
    logic [7:0] scr_host_q[2:7];  // indexes 22-27
    logic [7:0] scr_bmc_q[0:7];  // indexes 28-2F
    logic [3:0] hicrb_ie_q;  // HICRB [11:8]
    logic [3:0] hisr0_q;  // HISR0 [3:0]
    logic [3:0] hisr1_status_q;  // HISR1 [7:4]

    wire unlocked = lock_q == UNLOCKED;
    wire host_is_data = host_address[2];
    wire data_wr = host_write && host_is_data && unlocked;
    wire [7:0] wbyte = host_writedata[7:0];

    // ---------------------------------------------------------------------
    // Configuration read (combinational on the current index and LDN).
    // ---------------------------------------------------------------------
    function automatic logic [7:0] cfg_read();
        logic [7:0] v;
        v = 8'h00;
        if (index_q < 8'h30) begin
            unique case (index_q)
                8'h07: v = {4'h0, ldn_q};
                8'h20: v = CHIP_ID;
                8'h21: v = {bmc2sio_status_q, sio2bmc_q};
                8'h22, 8'h23, 8'h24, 8'h25, 8'h26, 8'h27: v = scr_host_q[index_q[2:0]];
                8'h28, 8'h29, 8'h2A, 8'h2B, 8'h2C, 8'h2D, 8'h2E, 8'h2F: v = scr_bmc_q[index_q[2:0]];
                default: v = 8'h00;
            endcase
        end else begin
            unique case (ldn_q)
                4'h2:
                unique case (index_q)
                    8'h30: v = l2_30;
                    8'h60: v = l2_60;
                    8'h61: v = l2_61;
                    8'h70: v = l2_70;
                    8'h71: v = l2_71;
                    8'hF0: v = l2_f0;
                    default: v = 8'h00;
                endcase
                4'h3:
                unique case (index_q)
                    8'h30: v = l3_30;
                    8'h60: v = l3_60;
                    8'h61: v = l3_61;
                    8'h70: v = l3_70;
                    8'h71: v = l3_71;
                    8'hF0: v = l3_f0;
                    default: v = 8'h00;
                endcase
                4'hE:
                unique case (index_q)
                    8'h30: v = le_30;
                    8'h60: v = le_60;
                    8'h61: v = le_61;
                    8'h70: v = le_70;
                    8'h71: v = le_71;
                    default: v = 8'h00;
                endcase
                default: v = 8'h00;
            endcase
        end
        return v;
    endfunction

    // ---------------------------------------------------------------------
    // Platform-reset domain: lock, index, LDN, LDN 02/03, LDN 0E enable.
    // ---------------------------------------------------------------------
    wire plt_reset_n = reset_n && pltrst_n;
    always_ff @(posedge clk) begin
        if (!plt_reset_n) begin
            lock_q <= LOCKED;
            index_q <= 8'h00;
            ldn_q <= 4'h0;
            l2_30 <= LDN2_30;
            l2_60 <= LDN2_60;
            l2_61 <= LDN2_61;
            l2_70 <= LDN2_70;
            l2_71 <= LDN2_71;
            l2_f0 <= 8'h00;
            l3_30 <= LDN3_30;
            l3_60 <= LDN3_60;
            l3_61 <= LDN3_61;
            l3_70 <= LDN3_70;
            l3_71 <= LDN3_71;
            l3_f0 <= 8'h00;
            le_30 <= LDNE_30;
        end else begin
            if (host_write && !host_is_data) begin
                unique case (lock_q)
                    LOCKED: lock_q <= (wbyte == 8'hA5) ? UNLOCK1 : LOCKED;
                    UNLOCK1: lock_q <= (wbyte == 8'hA5) ? UNLOCKED : LOCKED;
                    default:
                    if (wbyte == 8'hAA) lock_q <= LOCKED;
                    else index_q <= wbyte;
                endcase
            end
            if (data_wr) begin
                if (index_q == 8'h07) ldn_q <= wbyte[3:0];
                else if (index_q >= 8'h30) begin
                    unique case (ldn_q)
                        4'h2:
                        unique case (index_q)
                            8'h30: l2_30 <= {7'h0, wbyte[0]};
                            8'h60: l2_60 <= wbyte;
                            8'h61: l2_61 <= {wbyte[7:3], 3'b000};
                            8'h70: l2_70 <= {4'h0, wbyte[3:0]};
                            8'h71: l2_71 <= {6'h0, wbyte[1:0]};
                            8'hF0: l2_f0 <= {5'h0, wbyte[2:0]};
                            default: ;
                        endcase
                        4'h3:
                        unique case (index_q)
                            8'h30: l3_30 <= {7'h0, wbyte[0]};
                            8'h60: l3_60 <= wbyte;
                            8'h61: l3_61 <= {wbyte[7:3], 3'b000};
                            8'h70: l3_70 <= {4'h0, wbyte[3:0]};
                            8'h71: l3_71 <= {6'h0, wbyte[1:0]};
                            8'hF0: l3_f0 <= {5'h0, wbyte[2:0]};
                            default: ;
                        endcase
                        4'hE: if (index_q == 8'h30) le_30 <= {7'h0, wbyte[0]};
                        default: ;
                    endcase
                end
            end
        end
    end

    // ---------------------------------------------------------------------
    // BMC-reset domain: LDN 0E base/IRQ, global scratch and software
    // interrupts, and the BMC-side control.
    // ---------------------------------------------------------------------
    wire csr_wr = csr_write;
    logic [3:0] sio2bmc_rise;
    always_comb begin
        sio2bmc_rise = '0;
        if (data_wr && index_q == 8'h21) sio2bmc_rise = wbyte[3:0] & ~sio2bmc_q;
    end
    logic [3:0] hisr0_rise;
    always_comb begin
        hisr0_rise = '0;
        if (csr_wr && csr_address == HISR0 && csr_byteenable[0])
            hisr0_rise = csr_writedata[3:0] & ~hisr0_q;
    end

    always_ff @(posedge clk) begin
        if (!reset_n) begin
            le_60 <= LDNE_60;
            le_61 <= LDNE_61;
            le_70 <= LDNE_70;
            le_71 <= LDNE_71;
            sio2bmc_q <= '0;
            bmc2sio_status_q <= '0;
            for (int i = 2; i <= 7; i++) scr_host_q[i] <= 8'h00;
            for (int i = 0; i <= 7; i++) scr_bmc_q[i] <= 8'h00;
            scr_bmc_q[0] <= SCR28_RESET;
            hicrb_ie_q <= '0;
            hisr0_q <= '0;
            hisr1_status_q <= '0;
        end else begin
            // Host writes.
            if (data_wr && ldn_q == 4'hE) begin
                unique case (index_q)
                    8'h60: le_60 <= wbyte;
                    8'h61: le_61 <= {wbyte[7:6], 6'h0};
                    8'h70: le_70 <= {4'h0, wbyte[3:0]};
                    8'h71: le_71 <= {6'h0, wbyte[1:0]};
                    default: ;
                endcase
            end
            if (data_wr && index_q == 8'h21) sio2bmc_q <= wbyte[3:0];
            if (data_wr && index_q >= 8'h22 && index_q <= 8'h27) scr_host_q[index_q[2:0]] <= wbyte;

            // Index 21 [7:4]: the BMC sets, the host clears (write 1). The clear
            // applies to the old status, so a rise on the same clock stays set.
            bmc2sio_status_q <= (bmc2sio_status_q & ~(
                (data_wr && index_q == 8'h21) ? wbyte[7:4] : 4'h0
            )) | hisr0_rise;

            // HISR1 [7:4]: set on each rising index 21 bit, BMC clears.
            hisr1_status_q <= (hisr1_status_q & ~(
                (csr_wr && csr_address == HISR1 && csr_byteenable[0]) ? csr_writedata[7:4] : 4'h0
            )) | sio2bmc_rise;

            if (csr_wr) begin
                unique case (csr_address)
                    HICRB: if (csr_byteenable[1]) hicrb_ie_q <= csr_writedata[11:8];
                    HISR0: if (csr_byteenable[0]) hisr0_q <= csr_writedata[3:0];
                    SCR0SIO:
                    for (int b = 0; b < 4; b++)
                    if (csr_byteenable[b]) scr_bmc_q[b] <= csr_writedata[8*b+:8];
                    SCR1SIO:
                    for (int b = 0; b < 4; b++)
                    if (csr_byteenable[b]) scr_bmc_q[4+b] <= csr_writedata[8*b+:8];
                    default: ;
                endcase
            end
        end
    end

    assign irq = |(hisr1_status_q & hicrb_ie_q);

    // ---------------------------------------------------------------------
    // Published resources.
    // ---------------------------------------------------------------------
    assign res_com1_en = l2_30[0];
    assign res_com1_base = {l2_60, l2_61[7:3], 3'b000};
    assign res_com1_irq = l2_70[3:0];
    assign res_com2_en = l3_30[0];
    assign res_com2_base = {l3_60, l3_61[7:3], 3'b000};
    assign res_com2_irq = l3_70[3:0];
    assign res_mbox_en = le_30[0];
    assign res_mbox_base = {le_60, le_61[7:6], 6'h00};
    assign res_mbox_irq = le_70[3:0];
    assign rt_com1_en = l2_30[0];
    assign rt_com1_irq = l2_70[3:0];
    assign rt_com1_type = l2_71[1:0];
    assign rt_com2_en = l3_30[0];
    assign rt_com2_irq = l3_70[3:0];
    assign rt_com2_type = l3_71[1:0];
    assign rt_mbox_en = le_30[0];
    assign rt_mbox_irq = le_70[3:0];
    assign rt_mbox_type = le_71[1:0];

    // ---------------------------------------------------------------------
    // Read data, one clock after the read; neither agent stalls.
    // ---------------------------------------------------------------------
    assign host_waitrequest = 1'b0;
    assign csr_waitrequest = 1'b0;

    logic [31:0] csr_rdata_next;
    always_comb begin
        csr_rdata_next = '0;
        unique case (csr_address)
            HICRB: csr_rdata_next = {20'h0, hicrb_ie_q, 8'h0};
            HISR0: csr_rdata_next = {28'h0, hisr0_q};
            HISR1: csr_rdata_next = {24'h0, hisr1_status_q, sio2bmc_q};
            SCR0SIO: csr_rdata_next = {scr_bmc_q[3], scr_bmc_q[2], scr_bmc_q[1], scr_bmc_q[0]};
            SCR1SIO: csr_rdata_next = {scr_bmc_q[7], scr_bmc_q[6], scr_bmc_q[5], scr_bmc_q[4]};
            SCR2SIO:
            csr_rdata_next = {
                scr_host_q[4], scr_host_q[3], scr_host_q[2], bmc2sio_status_q, sio2bmc_q
            };
            SCR3SIO:
            csr_rdata_next = {
                4'h0, l3_30[0], l2_30[0], 2'b00, scr_host_q[7], scr_host_q[6], scr_host_q[5]
            };
            // This IP: [1:0] lock state (0 locked, 1 first 0xA5, 2 unlocked),
            // [11:8] selected LDN, [23:16] index.
            STATE: csr_rdata_next = {8'h0, index_q, 4'h0, ldn_q, 6'h0, lock_q};
            // LDN mirrors: [15:0] base, [19:16] IRQ, [24] enable.
            LDN2_MIRROR: csr_rdata_next = {7'h0, res_com1_en, 4'h0, res_com1_irq, res_com1_base};
            LDN3_MIRROR: csr_rdata_next = {7'h0, res_com2_en, 4'h0, res_com2_irq, res_com2_base};
            LDNE_MIRROR: csr_rdata_next = {7'h0, res_mbox_en, 4'h0, res_mbox_irq, res_mbox_base};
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
                if (!host_is_data) host_readdata <= {24'h0, unlocked ? index_q : 8'hFF};
                else host_readdata <= {24'h0, unlocked ? cfg_read() : 8'hFF};
            end
        end
    end


    // ---------------------------------------------------------------------
    // SignalTap debug port. Synthesis removes it unless something taps it.
    // ---------------------------------------------------------------------
    assign dbg_bus = {2'h0, pltrst_n, index_q, ldn_q, unlocked};
    always_ff @(posedge clk) begin
        if (!reset_n) begin
            dbg_trig <= 1'b0;
        end else begin
            dbg_trig <= host_write && host_is_data && !unlocked;
        end
    end

endmodule

`default_nettype wire
