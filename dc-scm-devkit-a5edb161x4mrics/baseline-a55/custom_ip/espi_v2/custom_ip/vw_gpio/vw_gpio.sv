`timescale 1 ps / 1 ps
`default_nettype none

// Virtual-wire GPIO expander. See docs/user/vw_gpio.md.
//
// GPIO groups 0 to GROUPS-1 are eSPI VW indexes 0x80 + g, four wires each (the
// Avenue City vGPIO range for the BMC is 0x80-0x8F). Each group is one
// direction (DIR, lockable with CONTROL.LOCK):
// - Target-to-Host: its levels come from the gpio_in pins or from T2H_SW (SRC).
//   When they differ from what the host has, the group is offered on vw_out
//   with a valid bit for each wire that changed. vw_out_reset (eSPI Reset#)
//   puts the host's view back to 0, so only wires that are 1 are sent again.
//   vw_out_resync (the Target's PLTRST# flush of its queue, which may drop
//   groups already handed over) sends every Target-to-Host group again with
//   all four valid bits.
// - Host-to-Target: each group received on vw_in updates the wires whose
//   valid bit is set, drives gpio_out, and sets H2T_CHG for wires that change.
// Indexes 0x50-0x5F (GP50, when GP50_EN) are received the same way into GP50
// and GP50_CHG. Any other received group sets STATUS.IGNORED.
//
// gpio_in and gpio_out are 128 bits wide; bits 4*GROUPS and up are unused.
module vw_gpio #(
    parameter int unsigned        GROUPS    = 16,
    parameter bit                 GP50_EN   = 1'b1,
    parameter logic        [31:0] DIR_RESET = 32'hFFFF_FFFF
) (
    input wire clk,
    input wire reset_n,

    // To the eSPI Target's vw_ext conduit.
    output logic       vw_out_valid,
    output logic [7:0] vw_out_index,
    output logic [7:0] vw_out_data,
    input  wire        vw_out_ready,
    input  wire        vw_out_reset,
    input  wire        vw_out_resync,
    input  wire        vw_in_valid,
    input  wire  [7:0] vw_in_index,
    input  wire  [7:0] vw_in_data,

    // Pins (group g in bits 4g+3:4g).
    input  wire  [127:0] gpio_in,
    output logic [127:0] gpio_out,

    // csr: Avalon-MM agent (8-bit byte address).
    input  wire  [ 7:0] csr_address,
    input  wire         csr_read,
    input  wire         csr_write,
    input  wire  [31:0] csr_writedata,
    input  wire  [ 3:0] csr_byteenable,
    output logic [31:0] csr_readdata,
    output logic        csr_waitrequest,
    output logic        csr_readdatavalid,

    output logic irq,

    // SignalTap debug port (docs/user: section Debug).
    output logic [47:0] dbg_bus,
    output logic        dbg_trig
);
    if (GROUPS < 1 || GROUPS > 32) begin : g_bad_groups
        $error("vw_gpio: GROUPS must be 1 to 32");
    end

    localparam logic [31:0] GMASK = (GROUPS == 32) ? 32'hFFFF_FFFF : ((32'h1 << GROUPS) - 32'h1);

    // ---------------------------------------------------------------------
    // Configuration
    // ---------------------------------------------------------------------
    logic lock;
    logic [31:0] dir;  // 1: Target-to-Host
    logic [31:0] src;  // 1: from T2H_SW
    logic [2:0] irq_en;
    logic [127:0] t2h_sw;

    // ---------------------------------------------------------------------
    // Target-to-Host: what the host has (sent), and the group on offer
    // ---------------------------------------------------------------------
    logic [127:0] t2h;  // the levels to send
    always_comb begin
        for (int g = 0; g < 32; g++)
        t2h[4*g+:4] = !(dir[g] && GMASK[g]) ? 4'h0 : src[g] ? t2h_sw[4*g+:4] : gpio_in[4*g+:4];
    end
    logic [127:0] sent;
    logic [31:0] resend;  // groups to send whole after vw_out_resync
    logic [31:0] pend;  // groups whose levels differ from what the host has
    always_comb begin
        for (int g = 0; g < 32; g++)
        pend[g] = dir[g] && GMASK[g] && (resend[g] || t2h[4*g+:4] != sent[4*g+:4]);
    end
    logic [4:0] out_g;  // the group on offer
    logic [3:0] out_val;
    logic [31:0] sent_count;

    // Lowest pending group after the last one sent (round robin).
    logic [4:0] rr;
    logic [4:0] pick;
    logic pick_ok;
    always_comb begin
        pick = '0;
        pick_ok = 1'b0;
        for (int k = 0; k < 32; k++) begin
            logic [4:0] g;
            g = rr + 5'(k);
            if (!pick_ok && pend[g]) begin
                pick = g;
                pick_ok = 1'b1;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!reset_n || vw_out_reset) begin
            sent <= '0;
            vw_out_valid <= 1'b0;
            vw_out_index <= 8'h00;
            vw_out_data <= 8'h00;
            out_g <= '0;
            out_val <= '0;
            rr <= '0;
            resend <= '0;
        end else if (vw_out_resync) begin
            // The group on offer was not taken; every group goes again.
            vw_out_valid <= 1'b0;
            resend <= '1;
        end else if (vw_out_valid) begin
            // The Target takes the group on ready (it is then always sent).
            if (vw_out_ready) begin
                sent[4*out_g+:4] <= out_val;
                resend[out_g] <= 1'b0;
                vw_out_valid <= 1'b0;
                rr <= out_g + 5'd1;
            end else if (!(dir[out_g] && GMASK[out_g])) begin
                // DIR made the group Host-to-Target before it was taken:
                // withdraw it (on a clock without ready, so nothing was sent).
                vw_out_valid <= 1'b0;
            end
        end else if (pick_ok) begin
            vw_out_valid <= 1'b1;
            vw_out_index <= 8'h80 + 8'(pick);
            vw_out_data <= {resend[pick] ? 4'hF : t2h[4*pick+:4] ^ sent[4*pick+:4], t2h[4*pick+:4]};
            out_g <= pick;
            out_val <= t2h[4*pick+:4];
        end
    end

    always_ff @(posedge clk) begin
        if (!reset_n) sent_count <= '0;
        else if (vw_out_valid && vw_out_ready) sent_count <= sent_count + (sent_count != '1);
    end

    // ---------------------------------------------------------------------
    // Host-to-Target and GP50
    // ---------------------------------------------------------------------
    logic [127:0] h2t;
    logic [127:0] h2t_chg;
    logic [63:0] gp50;
    logic [63:0] gp50_chg;
    logic ignored;
    logic [31:0] recv_count;
    logic [7:0] last_in_index;
    logic [7:0] last_in_data;
    assign gpio_out = h2t;

    wire [7:0] in_g = vw_in_index - 8'h80;
    wire [7:0] in_p = vw_in_index - 8'h50;
    wire in_gpio = vw_in_index >= 8'h80 && in_g < 8'(GROUPS) && !dir[in_g[4:0]];
    wire in_gp50 = GP50_EN && vw_in_index >= 8'h50 && vw_in_index <= 8'h5F;

    // CSR write strobes, declared here so the state below can use them.
    logic h2t_chg_wren;
    logic [31:0] h2t_chg_wdata;
    logic [1:0] h2t_chg_waddr;
    logic gp50_chg_wren;
    logic [31:0] gp50_chg_wdata;
    logic gp50_chg_waddr;
    logic status_wren;
    logic [31:0] status_wdata;
    logic [3:0] status_wstrb, h2t_chg_wstrb, gp50_chg_wstrb;
    // The bits of a 32-bit word that a write's byte strobes enable.
    function automatic logic [31:0] be_mask(input logic [3:0] strb);
        return {{8{strb[3]}}, {8{strb[2]}}, {8{strb[1]}}, {8{strb[0]}}};
    endfunction

    always_ff @(posedge clk) begin
        if (!reset_n) begin
            h2t <= '0;
            h2t_chg <= '0;
            gp50 <= '0;
            gp50_chg <= '0;
            ignored <= 1'b0;
            recv_count <= '0;
            last_in_index <= 8'h00;
            last_in_data <= 8'h00;
        end else begin
            // Write-1-to-clear first, only in the enabled byte lanes; a change
            // on the same clock stays set.
            if (h2t_chg_wren)
                h2t_chg[32*h2t_chg_waddr+:32] <= h2t_chg[32*h2t_chg_waddr+:32] &
                ~(h2t_chg_wdata & be_mask(
                    h2t_chg_wstrb
                ));
            if (gp50_chg_wren)
                gp50_chg[32*gp50_chg_waddr+:32] <= gp50_chg[32*gp50_chg_waddr+:32] &
                ~(gp50_chg_wdata & be_mask(
                    gp50_chg_wstrb
                ));
            if (status_wren && status_wstrb[0] && status_wdata[2]) ignored <= 1'b0;
            if (vw_in_valid) begin
                last_in_index <= vw_in_index;
                last_in_data <= vw_in_data;
                if (in_gpio) begin
                    for (int b = 0; b < 4; b++) begin
                        if (vw_in_data[4+b]) begin
                            h2t[4*in_g[4:0]+b] <= vw_in_data[b];
                            if (h2t[4*in_g[4:0]+b] != vw_in_data[b]) h2t_chg[4*in_g[4:0]+b] <= 1'b1;
                        end
                    end
                    recv_count <= recv_count + (recv_count != '1);
                end else if (in_gp50) begin
                    for (int b = 0; b < 4; b++) begin
                        if (vw_in_data[4+b]) begin
                            gp50[4*in_p[3:0]+b] <= vw_in_data[b];
                            if (gp50[4*in_p[3:0]+b] != vw_in_data[b])
                                gp50_chg[4*in_p[3:0]+b] <= 1'b1;
                        end
                    end
                    recv_count <= recv_count + (recv_count != '1);
                end else begin
                    ignored <= 1'b1;
                end
            end
        end
    end

    assign irq = (irq_en[0] && |h2t_chg) || (irq_en[1] && |gp50_chg) || (irq_en[2] && ignored);

    // ---------------------------------------------------------------------
    // CSRs (all external)
    // ---------------------------------------------------------------------
    logic [6:0] axi_awaddr;
    logic axi_awvalid;
    logic axi_awready;
    logic [31:0] axi_wdata;
    logic [3:0] axi_wstrb;
    logic axi_wvalid;
    logic axi_wready;
    logic [1:0] axi_bresp;
    logic axi_bvalid;
    logic axi_bready;
    logic [6:0] axi_araddr;
    logic axi_arvalid;
    logic axi_arready;
    logic [31:0] axi_rdata;
    logic [1:0] axi_rresp;
    logic axi_rvalid;
    logic axi_rready;

    logic info_rden, control_rden, dir_rden, src_rden, irq_en_rden, status_rden;
    logic sent_count_rden, recv_count_rden, t2h_sw_rden, t2h_rden, h2t_rden, h2t_chg_rden;
    logic gp50_rden, gp50_chg_rden;
    logic [1:0] t2h_sw_raddr, t2h_raddr, h2t_raddr, h2t_chg_raddr;
    logic gp50_raddr, gp50_chg_raddr;
    logic control_wren, dir_wren, src_wren, irq_en_wren, t2h_sw_wren;
    logic [31:0] control_wdata, dir_wdata, src_wdata, irq_en_wdata, t2h_sw_wdata;
    logic [3:0] control_wstrb, dir_wstrb, src_wstrb, irq_en_wstrb, t2h_sw_wstrb;
    logic [1:0] t2h_sw_waddr;
    // One read is outstanding at a time.
    logic rd_valid;

    espi_avmm_axil #(
        .ADDR_W    (8),
        .AXI_ADDR_W(7)
    ) u_csr_bridge (
        .clk              (clk),
        .reset_n          (reset_n),
        .avs_address      (csr_address),
        .avs_read         (csr_read),
        .avs_write        (csr_write),
        .avs_writedata    (csr_writedata),
        .avs_byteenable   (csr_byteenable),
        .avs_waitrequest  (csr_waitrequest),
        .avs_readdata     (csr_readdata),
        .avs_readdatavalid(csr_readdatavalid),
        .m_axi_awaddr     (axi_awaddr),
        .m_axi_awvalid    (axi_awvalid),
        .m_axi_awready    (axi_awready),
        .m_axi_wdata      (axi_wdata),
        .m_axi_wstrb      (axi_wstrb),
        .m_axi_wvalid     (axi_wvalid),
        .m_axi_wready     (axi_wready),
        .m_axi_bresp      (axi_bresp),
        .m_axi_bvalid     (axi_bvalid),
        .m_axi_bready     (axi_bready),
        .m_axi_araddr     (axi_araddr),
        .m_axi_arvalid    (axi_arvalid),
        .m_axi_arready    (axi_arready),
        .m_axi_rdata      (axi_rdata),
        .m_axi_rresp      (axi_rresp),
        .m_axi_rvalid     (axi_rvalid),
        .m_axi_rready     (axi_rready)
    );

    vw_gpio_csr u_csr (
        .clk                  (clk),
        .rst                  (!reset_n),
        .s_axi_awaddr         (axi_awaddr),
        .s_axi_awvalid        (axi_awvalid),
        .s_axi_awready        (axi_awready),
        .s_axi_wdata          (axi_wdata),
        .s_axi_wstrb          (axi_wstrb),
        .s_axi_wvalid         (axi_wvalid),
        .s_axi_wready         (axi_wready),
        .s_axi_bresp          (axi_bresp),
        .s_axi_bvalid         (axi_bvalid),
        .s_axi_bready         (axi_bready),
        .s_axi_araddr         (axi_araddr),
        .s_axi_arvalid        (axi_arvalid),
        .s_axi_arready        (axi_arready),
        .s_axi_rdata          (axi_rdata),
        .s_axi_rresp          (axi_rresp),
        .s_axi_rvalid         (axi_rvalid),
        .s_axi_rready         (axi_rready),
        .info_rden            (info_rden),
        .info_rdata           ({8'h0, 8'h80, 7'h0, GP50_EN, 2'b0, 6'(GROUPS)}),
        .info_rdatavalid      (rd_valid),
        .control_wren         (control_wren),
        .control_wdata        (control_wdata),
        .control_wstrb        (control_wstrb),
        .control_rden         (control_rden),
        .control_rdata        ({31'h0, lock}),
        .control_rdatavalid   (rd_valid),
        .dir_wren             (dir_wren),
        .dir_wdata            (dir_wdata),
        .dir_wstrb            (dir_wstrb),
        .dir_rden             (dir_rden),
        .dir_rdata            (dir & GMASK),
        .dir_rdatavalid       (rd_valid),
        .src_wren             (src_wren),
        .src_wdata            (src_wdata),
        .src_wstrb            (src_wstrb),
        .src_rden             (src_rden),
        .src_rdata            (src & GMASK),
        .src_rdatavalid       (rd_valid),
        .irq_en_wren          (irq_en_wren),
        .irq_en_wdata         (irq_en_wdata),
        .irq_en_wstrb         (irq_en_wstrb),
        .irq_en_rden          (irq_en_rden),
        .irq_en_rdata         ({29'h0, irq_en}),
        .irq_en_rdatavalid    (rd_valid),
        .status_wren          (status_wren),
        .status_wdata         (status_wdata),
        .status_wstrb         (status_wstrb),
        .status_rden          (status_rden),
        .status_rdata         ({29'h0, ignored, |gp50_chg, |h2t_chg}),
        .status_rdatavalid    (rd_valid),
        .sent_count_rden      (sent_count_rden),
        .sent_count_rdata     (sent_count),
        .sent_count_rdatavalid(rd_valid),
        .recv_count_rden      (recv_count_rden),
        .recv_count_rdata     (recv_count),
        .recv_count_rdatavalid(rd_valid),
        .t2h_sw_wren          (t2h_sw_wren),
        .t2h_sw_wdata         (t2h_sw_wdata),
        .t2h_sw_wstrb         (t2h_sw_wstrb),
        .t2h_sw_waddr         (t2h_sw_waddr),
        .t2h_sw_rden          (t2h_sw_rden),
        .t2h_sw_rdata         (t2h_sw[32*t2h_sw_raddr+:32]),
        .t2h_sw_rdatavalid    (rd_valid),
        .t2h_sw_raddr         (t2h_sw_raddr),
        .t2h_rden             (t2h_rden),
        .t2h_rdata            (t2h[32*t2h_raddr+:32]),
        .t2h_rdatavalid       (rd_valid),
        .t2h_raddr            (t2h_raddr),
        .h2t_rden             (h2t_rden),
        .h2t_rdata            (h2t[32*h2t_raddr+:32]),
        .h2t_rdatavalid       (rd_valid),
        .h2t_raddr            (h2t_raddr),
        .h2t_chg_wren         (h2t_chg_wren),
        .h2t_chg_wdata        (h2t_chg_wdata),
        .h2t_chg_wstrb        (h2t_chg_wstrb),
        .h2t_chg_waddr        (h2t_chg_waddr),
        .h2t_chg_rden         (h2t_chg_rden),
        .h2t_chg_rdata        (h2t_chg[32*h2t_chg_raddr+:32]),
        .h2t_chg_rdatavalid   (rd_valid),
        .h2t_chg_raddr        (h2t_chg_raddr),
        .gp50_rden            (gp50_rden),
        .gp50_rdata           (gp50[32*gp50_raddr+:32]),
        .gp50_rdatavalid      (rd_valid),
        .gp50_raddr           (gp50_raddr),
        .gp50_chg_wren        (gp50_chg_wren),
        .gp50_chg_wdata       (gp50_chg_wdata),
        .gp50_chg_wstrb       (gp50_chg_wstrb),
        .gp50_chg_waddr       (gp50_chg_waddr),
        .gp50_chg_rden        (gp50_chg_rden),
        .gp50_chg_rdata       (gp50_chg[32*gp50_chg_raddr+:32]),
        .gp50_chg_rdatavalid  (rd_valid),
        .gp50_chg_raddr       (gp50_chg_raddr)
    );

    // Read data comes straight from the state, addressed by *_raddr, which
    // is valid from the clock after the read strobe; rdatavalid follows the
    // strobe by that one clock (as espi_host does for VW_RX).
    always_ff @(posedge clk) begin
        if (!reset_n) begin
            rd_valid <= 1'b0;
        end else begin
            rd_valid <= info_rden || control_rden || dir_rden || src_rden || irq_en_rden ||
                status_rden || sent_count_rden || recv_count_rden || t2h_sw_rden || t2h_rden ||
                h2t_rden || h2t_chg_rden || gp50_rden || gp50_chg_rden;
        end
    end

    // Configuration writes, each only in its enabled byte lanes. DIR and SRC
    // ignore writes while LOCK is set.
    always_ff @(posedge clk) begin
        if (!reset_n) begin
            lock <= 1'b0;
            dir <= DIR_RESET;
            src <= '0;
            irq_en <= '0;
            t2h_sw <= '0;
        end else begin
            if (control_wren && control_wstrb[0] && control_wdata[0]) lock <= 1'b1;
            if (dir_wren && !lock)
                dir <= (dir & ~be_mask(dir_wstrb)) | (dir_wdata & be_mask(dir_wstrb));
            if (src_wren && !lock)
                src <= (src & ~be_mask(src_wstrb)) | (src_wdata & be_mask(src_wstrb));
            if (irq_en_wren && irq_en_wstrb[0]) irq_en <= irq_en_wdata[2:0];
            if (t2h_sw_wren)
                t2h_sw[32*t2h_sw_waddr+:32] <= (t2h_sw[32*t2h_sw_waddr+:32] & ~be_mask(
                    t2h_sw_wstrb
                )) | (t2h_sw_wdata & be_mask(
                    t2h_sw_wstrb
                ));
        end
    end

    // ---------------------------------------------------------------------
    // SignalTap debug port. Synthesis removes it unless something taps it.
    // ---------------------------------------------------------------------
    assign dbg_bus = {
        10'h0,
        vw_out_resync,
        vw_out_reset,
        lock,
        vw_in_valid,
        vw_out_ready,
        vw_out_valid,
        vw_out_data,
        vw_out_index,
        last_in_data,
        last_in_index
    };
    always_ff @(posedge clk) begin
        if (!reset_n) dbg_trig <= 1'b0;
        else dbg_trig <= vw_in_valid && !in_gpio && !in_gp50;
    end

endmodule

`default_nettype wire
