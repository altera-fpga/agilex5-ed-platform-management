`timescale 1 ps / 1 ps
`default_nettype none

// IRQ mapper (H07): host interrupts as eSPI Interrupt Event virtual wires.
// See docs/user/irq_mapper.md.
//
// Sources, in this order: 0 COM1, 1 COM2 (uart_irq), 2 the SIO mailbox
// (mbox_irq), then KCS_PORTS KCS channels (kcsN_*), then EXT_SOURCES external
// inputs (ext_irq, asynchronous, synchronized here), then SW_IRQS firmware
// IRQs (SW_LEVEL). Each has a route: an IRQ 0-255, an enable and an edge
// flag. COM1, COM2 and the mailbox take theirs live from sio_config (LDN
// 0x30 enable, 0x70 IRQ, 0x71 type; IRQ 0 is "none"), each KCS channel from
// its SerIRQ fields, the others from EXT_ROUTE and SW_ROUTE.
//
// 841685 §5.2.2.1 (Table 15): IRQ virtual wires are active high (level 1 is
// asserted) whatever the source's polarity, so a "low level" type is sent
// like a high one. A level IRQ is sent on every change of its level, the OR
// of the level sources routed to it (shared lines are allowed). An edge
// source (0x71 = 10, rising edge) sends each assertion as a 1-then-0 pair
// and nothing on deassertion. An assertion is a rise of the source's armed
// level (asserted, enabled, edge type), so enabling an asserted source, or
// releasing irq_evt_hold with it asserted, also sends a pulse. One more rise
// is queued behind the pulse being sent; further rises before that one is
// sent merge into it (the host services an edge IRQ, it does not count
// them). Edge IRQs must not be shared (STATUS.EDGE_SHARED): an edge source
// sends no pulse while a level source on its IRQ is asserted, since the
// pulse's low half would clear that level; the IRQ carries the OR of its
// level sources.
//
// sent[i] is the last level the Target took for IRQ i. A scanner visits the
// IRQs in turn (round robin) and offers IRQ i on irq_evt when the level its
// sources give differs from sent[i]; the offer is held until irq_evt_ready.
// Edge pulses go first. When a level source's route changes, it leaves its
// old IRQ first (MOVING): the scanner deasserts the old IRQ if no other
// source holds it, and only then does the source join its new IRQ. The
// scanner leaves that IRQ only when the level the Target took there is the
// one its remaining sources give, so a high offered before the move and
// taken after it is followed by the low before the new IRQ is asserted.
//
// irq_evt_hold (eSPI Reset#, PLTRST# asserted, VW channel disabled): the host's
// IRQ levels are deasserted, so sent is cleared, nothing is offered, and the
// routes are taken as they are. When it falls, every asserted IRQ is sent,
// and so is every IRQ the host may still hold high (hhi: its last group
// taken was a high), at its current level: a disabled channel keeps the
// groups already queued in the Target, and a host may keep its levels when
// a PLTRST# command's response is lost, so a stale high is followed by the
// current level.
// irq_evt_resync (a GET_VWIRE that carried an IRQ group was cut): every IRQ
// sent since the hold is offered again at its current level, and if the lost
// group (irq_evt_lost) was the high half of an edge pulse, the pulse is sent
// again.
module irq_mapper #(
    parameter int unsigned        KCS_PORTS     = 1,
    parameter int unsigned        EXT_SOURCES   = 0,
    parameter int unsigned        SW_IRQS       = 16,
    // External input e: IRQ in bits 8e+7:8e, enable in bit e (edge 0).
    parameter logic        [63:0] EXT_IRQ_RESET = 64'h0,
    parameter logic        [ 7:0] EXT_EN_RESET  = 8'h0
) (
    input wire clk,
    input wire reset_n,

    // Interrupt receiver: bit 0 COM1, bit 1 COM2.
    input wire [1:0] uart_irq,
    // The SIO mailbox's host_irq.
    input wire       mbox_irq,

    // sio_config irq_routes.
    input wire       rt_com1_en,
    input wire [3:0] rt_com1_irq,
    input wire [1:0] rt_com1_type,
    input wire       rt_com2_en,
    input wire [3:0] rt_com2_irq,
    input wire [1:0] rt_com2_type,
    input wire       rt_mbox_en,
    input wire [3:0] rt_mbox_irq,
    input wire [1:0] rt_mbox_type,

    // KCS channels (kcs_mailbox host_irq).
    input wire       kcs0_level,
    input wire       kcs0_en,
    input wire [3:0] kcs0_id,
    input wire       kcs0_edge,
    input wire       kcs1_level,
    input wire       kcs1_en,
    input wire [3:0] kcs1_id,
    input wire       kcs1_edge,
    input wire       kcs2_level,
    input wire       kcs2_en,
    input wire [3:0] kcs2_id,
    input wire       kcs2_edge,
    input wire       kcs3_level,
    input wire       kcs3_en,
    input wire [3:0] kcs3_id,
    input wire       kcs3_edge,

    // External inputs (asynchronous levels; bits EXT_SOURCES and up unused).
    input wire [7:0] ext_irq,

    // To the eSPI Target's irq_evt conduit.
    output logic       irq_evt_valid,
    output logic       irq_evt_index,
    output logic [7:0] irq_evt_data,
    input  wire        irq_evt_ready,
    input  wire        irq_evt_hold,
    input  wire        irq_evt_resync,
    input  wire  [8:0] irq_evt_lost,

    // csr: Avalon-MM agent (10-bit byte address; 0x200 and up read 0).
    input  wire  [ 9:0] csr_address,
    input  wire         csr_read,
    input  wire         csr_write,
    input  wire  [31:0] csr_writedata,
    input  wire  [ 3:0] csr_byteenable,
    output logic [31:0] csr_readdata,
    output logic        csr_waitrequest,
    output logic        csr_readdatavalid,

    // SignalTap debug port (docs/user: section Debug).
    output logic [63:0] dbg_bus,
    output logic        dbg_trig
);
    localparam int unsigned S_KCS = 3;
    localparam int unsigned S_EXT = S_KCS + KCS_PORTS;
    localparam int unsigned S_SW = S_EXT + EXT_SOURCES;
    localparam int unsigned N = S_SW + SW_IRQS;

    if (KCS_PORTS > 4) begin : g_bad_kcs
        $error("irq_mapper: KCS_PORTS must be 0 to 4");
    end
    if (EXT_SOURCES > 8) begin : g_bad_ext
        $error("irq_mapper: EXT_SOURCES must be 0 to 8");
    end
    if (SW_IRQS > 16) begin : g_bad_sw
        $error("irq_mapper: SW_IRQS must be 0 to 16");
    end

    function automatic logic [31:0] be_mask(input logic [3:0] be);
        return {{8{be[3]}}, {8{be[2]}}, {8{be[1]}}, {8{be[0]}}};
    endfunction

    localparam logic [1:0] TYPE_RISING = 2'b10;

    // ---------------------------------------------------------------------
    // Configuration (CSR)
    // ---------------------------------------------------------------------
    logic [15:0] sw_level;
    logic [9:0] ext_route[8];  // [7:0] IRQ, [8] EN, [9] EDGE
    logic [9:0] sw_route[16];

    // ---------------------------------------------------------------------
    // Sources: level, enable, IRQ and edge flag of each
    // ---------------------------------------------------------------------
    logic [7:0] ext_q1, ext_q2;  // two-flop synchronizer for the pins
    always_ff @(posedge clk) begin
        if (!reset_n) begin
            ext_q1 <= '0;
            ext_q2 <= '0;
        end else begin
            ext_q1 <= ext_irq;
            ext_q2 <= ext_q1;
        end
    end

    wire [3:0] kcs_level = {kcs3_level, kcs2_level, kcs1_level, kcs0_level};
    wire [3:0] kcs_en = {kcs3_en, kcs2_en, kcs1_en, kcs0_en};
    wire [3:0] kcs_edge = {kcs3_edge, kcs2_edge, kcs1_edge, kcs0_edge};
    logic [3:0] kcs_id[4];
    always_comb begin
        kcs_id[0] = kcs0_id;
        kcs_id[1] = kcs1_id;
        kcs_id[2] = kcs2_id;
        kcs_id[3] = kcs3_id;
    end

    logic [31:0] s_lvl, s_en, s_edge;
    logic [7:0] s_irq[32];
    always_comb begin
        s_lvl = '0;
        s_en = '0;
        s_edge = '0;
        for (int s = 0; s < 32; s++) s_irq[s] = '0;
        s_lvl[0] = uart_irq[0];
        s_en[0] = rt_com1_en && rt_com1_irq != 4'h0;
        s_irq[0] = {4'h0, rt_com1_irq};
        s_edge[0] = rt_com1_type == TYPE_RISING;
        s_lvl[1] = uart_irq[1];
        s_en[1] = rt_com2_en && rt_com2_irq != 4'h0;
        s_irq[1] = {4'h0, rt_com2_irq};
        s_edge[1] = rt_com2_type == TYPE_RISING;
        s_lvl[2] = mbox_irq;
        s_en[2] = rt_mbox_en && rt_mbox_irq != 4'h0;
        s_irq[2] = {4'h0, rt_mbox_irq};
        s_edge[2] = rt_mbox_type == TYPE_RISING;
        for (int k = 0; k < int'(KCS_PORTS); k++) begin
            s_lvl[S_KCS+k] = kcs_level[k];
            s_en[S_KCS+k] = kcs_en[k];
            s_irq[S_KCS+k] = {4'h0, kcs_id[k]};
            s_edge[S_KCS+k] = kcs_edge[k];
        end
        for (int e = 0; e < int'(EXT_SOURCES); e++) begin
            s_lvl[S_EXT+e] = ext_q2[e];
            s_en[S_EXT+e] = ext_route[e][8];
            s_irq[S_EXT+e] = ext_route[e][7:0];
            s_edge[S_EXT+e] = ext_route[e][9];
        end
        for (int n = 0; n < int'(SW_IRQS); n++) begin
            s_lvl[S_SW+n] = sw_level[n];
            s_en[S_SW+n] = sw_route[n][8];
            s_irq[S_SW+n] = sw_route[n][7:0];
            s_edge[S_SW+n] = sw_route[n][9];
        end
    end

    // ---------------------------------------------------------------------
    // Active routes, the scanner and the offer
    // ---------------------------------------------------------------------
    logic [7:0] a_irq[32];
    logic [31:0] a_en, a_edge, mv;  // mv: leaving its old IRQ
    // elvl_q: each source's armed level on the last clock (asserted, enabled,
    // edge type, not moving; 0 in hold). epend: an edge pulse to send.
    // eagain: one more rise queued behind it.
    logic [31:0] elvl_q, epend, eagain;
    // hhi: the host may hold the IRQ high (the last group taken was a high).
    logic [255:0] sent, force_q, touched, hhi;
    logic [7:0] ptr;
    logic offer_valid, offer_lvl;
    logic [7:0] offer_irq;
    logic [4:0] offer_src;
    typedef enum logic [1:0] {
        K_LEVEL,
        K_EDGE_HI,
        K_EDGE_LO
    } kind_t;
    kind_t offer_kind;
    logic edge_shared;
    logic [31:0] events, resyncs;

    logic [31:0] changed;
    always_comb begin
        for (int s = 0; s < 32; s++) begin
            changed[s] = s_en[s] != a_en[s] || s_edge[s] != a_edge[s] ||
                (s_en[s] && s_irq[s] != a_irq[s]);
        end
    end

    // The sources on the IRQ under the scanner.
    logic [31:0] at_ptr;
    always_comb begin
        for (int s = 0; s < 32; s++) at_ptr[s] = a_en[s] && a_irq[s] == ptr;
    end
    wire [31:0] lvl_hit = at_ptr & ~a_edge & ~mv;
    wire desired = |(lvl_hit & s_lvl);
    wire pending = desired != sent[ptr] || force_q[ptr];
    // A level source is leaving the IRQ under the scanner.
    wire moving_here = |(at_ptr & mv);
    wire shared_edge_here = |(at_ptr & a_edge) && (at_ptr & (at_ptr - 32'h1)) != '0;

    // The lowest source with an edge pulse to send, and whether a level
    // source on its IRQ is asserted (its pulse would clear that level).
    logic [4:0] epick;
    always_comb begin
        epick = '0;
        for (int s = 31; s >= 0; s--) if (epend[s]) epick = 5'(s);
    end
    logic [31:0] ep_with;
    always_comb begin
        for (int s = 0; s < 32; s++) ep_with[s] = a_en[s] && a_irq[s] == a_irq[epick];
    end
    wire ep_shared = (ep_with & ~(32'h1 << epick) & ~a_edge & ~mv & s_lvl) != '0;

    // The armed level of each edge source, and its rises.
    wire [31:0] elvl = s_lvl & a_en & a_edge & ~mv;
    wire [31:0] erise = elvl & ~elvl_q;

    // The edge source of the IRQ group a cut GET_VWIRE lost, if that group
    // was the high half of a pulse: its pulse is sent again.
    logic [31:0] lost_edge;
    always_comb begin
        for (int s = 0; s < 32; s++) begin
            lost_edge[s] = irq_evt_resync && irq_evt_lost[7] && a_en[s] && a_edge[s] &&
                !mv[s] && a_irq[s] == {irq_evt_lost[8], irq_evt_lost[6:0]};
        end
    end

    logic status_wren;
    logic [31:0] status_wdata;
    logic [3:0] status_wstrb;

    // The scanner leaves its IRQ when the level offered there is taken (and,
    // while a source is leaving it, is the level the others give), or when
    // there is nothing to send for it.
    wire leave = offer_valid ?
        irq_evt_ready && offer_kind == K_LEVEL && (!moving_here || offer_lvl == desired) :
        !(|epend) && !pending;
    // The pulse picked is still an armed, unshared edge route; if not it is
    // dropped.
    wire ep_live = a_en[epick] && a_edge[epick] && !mv[epick];
    wire [31:0] edrop = (!offer_valid && |epend && !(ep_live && !ep_shared)) ? 32'h1 << epick : '0;
    // The edge pulse completing this clock (its low half taken).
    wire [31:0] edone = (offer_valid && irq_evt_ready && offer_kind == K_EDGE_LO) ?
        32'h1 << offer_src : '0;

    always_ff @(posedge clk) begin
        if (!reset_n) begin
            for (int s = 0; s < 32; s++) a_irq[s] <= '0;
            a_en <= '0;
            a_edge <= '0;
            mv <= '0;
            elvl_q <= '0;
            epend <= '0;
            eagain <= '0;
            sent <= '0;
            force_q <= '0;
            touched <= '0;
            hhi <= '0;
            ptr <= '0;
            offer_valid <= 1'b0;
            offer_lvl <= 1'b0;
            offer_irq <= '0;
            offer_src <= '0;
            offer_kind <= K_LEVEL;
            edge_shared <= 1'b0;
            events <= '0;
            resyncs <= '0;
        end else if (irq_evt_hold) begin
            // The host's IRQ levels are deasserted; take the routes as they are.
            for (int s = 0; s < 32; s++) a_irq[s] <= s_irq[s];
            a_en <= s_en;
            a_edge <= s_edge;
            mv <= '0;
            elvl_q <= '0;
            epend <= '0;
            eagain <= '0;
            sent <= '0;
            // Offered again on release: every IRQ the host may hold high.
            force_q <= hhi;
            touched <= '0;
            ptr <= '0;
            offer_valid <= 1'b0;
            if (status_wren && status_wstrb[0] && status_wdata[1]) edge_shared <= 1'b0;
        end else begin
            elvl_q <= elvl;
            if (status_wren && status_wstrb[0] && status_wdata[1]) edge_shared <= 1'b0;
            if (irq_evt_resync) begin
                force_q <= force_q | touched;
                resyncs <= resyncs + 32'(resyncs != '1);
            end

            // Route changes. A level source leaves its old IRQ first (below,
            // when the scanner has passed it); others take the new route now.
            for (int s = 0; s < 32; s++) begin
                if (!mv[s] && changed[s]) begin
                    if (a_en[s] && !a_edge[s]) begin
                        mv[s] <= 1'b1;
                    end else begin
                        a_en[s] <= s_en[s];
                        a_irq[s] <= s_irq[s];
                        a_edge[s] <= s_edge[s];
                    end
                end
            end

            // The offer.
            if (offer_valid) begin
                if (irq_evt_ready) begin
                    events <= events + 32'(events != '1);
                    touched[offer_irq] <= 1'b1;
                    hhi[offer_irq] <= offer_lvl;
                    unique case (offer_kind)
                        K_LEVEL: begin
                            sent[offer_irq] <= offer_lvl;
                            force_q[offer_irq] <= 1'b0;
                            offer_valid <= 1'b0;
                        end
                        K_EDGE_HI: begin
                            offer_lvl <= 1'b0;
                            offer_kind <= K_EDGE_LO;
                        end
                        default: begin
                            sent[offer_irq] <= 1'b0;
                            offer_valid <= 1'b0;
                        end
                    endcase
                end
            end else if (|epend) begin
                // Dropped (edrop, below) if no longer an armed edge route, or
                // while a level source on its IRQ is asserted.
                if (ep_live && ep_shared) begin
                    edge_shared <= 1'b1;
                end else if (ep_live) begin
                    offer_irq <= a_irq[epick];
                    offer_lvl <= 1'b1;
                    offer_kind <= K_EDGE_HI;
                    offer_src <= epick;
                    offer_valid <= 1'b1;
                end
            end else begin
                if (shared_edge_here) edge_shared <= 1'b1;
                if (pending) begin
                    offer_irq <= ptr;
                    offer_lvl <= desired;
                    offer_kind <= K_LEVEL;
                    offer_valid <= 1'b1;
                end
            end

            // Leaving an IRQ: the scanner moves on, and a source that was
            // leaving it takes its new route.
            if (leave) begin
                ptr <= ptr + 8'd1;
                for (int s = 0; s < 32; s++) begin
                    if (mv[s] && a_irq[s] == ptr) begin
                        mv[s] <= 1'b0;
                        a_en[s] <= s_en[s];
                        a_irq[s] <= s_irq[s];
                        a_edge[s] <= s_edge[s];
                    end
                end
            end

            // Edge sources (after the offer, so a rise on the clock a pulse
            // completes is kept): a rise, or the lost high half of a pulse,
            // queues a pulse, or one more behind the pulse pending; a pulse
            // completing takes the queued one. A route change drops both.
            for (int s = 0; s < 32; s++) begin
                logic r;
                r = erise[s] || lost_edge[s];
                if ((!mv[s] && changed[s] && !(a_en[s] && !a_edge[s])) || edrop[s]) begin
                    epend[s] <= 1'b0;
                    eagain[s] <= 1'b0;
                end else if (!epend[s]) begin
                    if (r) epend[s] <= 1'b1;
                end else if (edone[s]) begin
                    epend[s] <= eagain[s] || r;
                    eagain[s] <= eagain[s] && r;
                end else if (r) begin
                    eagain[s] <= 1'b1;
                end
            end
        end
    end

    assign irq_evt_valid = offer_valid;
    assign irq_evt_index = offer_irq[7];
    assign irq_evt_data = {offer_lvl, offer_irq[6:0]};

    // ---------------------------------------------------------------------
    // CSR block
    // ---------------------------------------------------------------------
    logic [8:0] axi_awaddr, axi_araddr;
    logic axi_awvalid, axi_awready, axi_wvalid, axi_wready, axi_bvalid, axi_bready;
    logic axi_arvalid, axi_arready, axi_rvalid, axi_rready;
    logic [31:0] axi_wdata, axi_rdata;
    logic [3:0] axi_wstrb;
    logic [1:0] axi_bresp, axi_rresp;

    logic info_rden, status_rden, src_level_rden, sw_level_rden, events_rden, resyncs_rden;
    logic ext_route_rden, sw_route_rden, active_route_rden, sent_rden;
    logic [2:0] ext_route_raddr, ext_route_waddr, sent_raddr;
    logic [3:0] sw_route_raddr, sw_route_waddr;
    logic [4:0] active_route_raddr;
    logic sw_level_wren, ext_route_wren, sw_route_wren;
    logic [31:0] sw_level_wdata, ext_route_wdata, sw_route_wdata;
    logic [3:0] sw_level_wstrb, ext_route_wstrb, sw_route_wstrb;
    logic rd_valid;

    espi_avmm_axil #(
        .ADDR_W    (10),
        .AXI_ADDR_W(9)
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

    wire [31:0] info_value = {
        3'h0, 5'(SW_IRQS), 4'h0, 4'(EXT_SOURCES), 5'h0, 3'(KCS_PORTS), 2'h0, 6'(N)
    };
    wire [4:0] ar = active_route_raddr;
    wire [31:0] active_route_value = {
        15'h0, s_lvl[ar], 5'h0, mv[ar], a_edge[ar], a_en[ar], a_irq[ar]
    };

    irq_mapper_csr u_csr (
        .clk                    (clk),
        .rst                    (!reset_n),
        .s_axi_awaddr           (axi_awaddr),
        .s_axi_awvalid          (axi_awvalid),
        .s_axi_awready          (axi_awready),
        .s_axi_wdata            (axi_wdata),
        .s_axi_wstrb            (axi_wstrb),
        .s_axi_wvalid           (axi_wvalid),
        .s_axi_wready           (axi_wready),
        .s_axi_bresp            (axi_bresp),
        .s_axi_bvalid           (axi_bvalid),
        .s_axi_bready           (axi_bready),
        .s_axi_araddr           (axi_araddr),
        .s_axi_arvalid          (axi_arvalid),
        .s_axi_arready          (axi_arready),
        .s_axi_rdata            (axi_rdata),
        .s_axi_rresp            (axi_rresp),
        .s_axi_rvalid           (axi_rvalid),
        .s_axi_rready           (axi_rready),
        .info_rden              (info_rden),
        .info_rdata             (info_value),
        .info_rdatavalid        (rd_valid),
        .status_wren            (status_wren),
        .status_wdata           (status_wdata),
        .status_wstrb           (status_wstrb),
        .status_rden            (status_rden),
        .status_rdata           ({29'h0, offer_valid, edge_shared, irq_evt_hold}),
        .status_rdatavalid      (rd_valid),
        .src_level_rden         (src_level_rden),
        .src_level_rdata        (s_lvl),
        .src_level_rdatavalid   (rd_valid),
        .sw_level_wren          (sw_level_wren),
        .sw_level_wdata         (sw_level_wdata),
        .sw_level_wstrb         (sw_level_wstrb),
        .sw_level_rden          (sw_level_rden),
        .sw_level_rdata         ({16'h0, sw_level}),
        .sw_level_rdatavalid    (rd_valid),
        .events_rden            (events_rden),
        .events_rdata           (events),
        .events_rdatavalid      (rd_valid),
        .resyncs_rden           (resyncs_rden),
        .resyncs_rdata          (resyncs),
        .resyncs_rdatavalid     (rd_valid),
        .ext_route_wren         (ext_route_wren),
        .ext_route_wdata        (ext_route_wdata),
        .ext_route_wstrb        (ext_route_wstrb),
        .ext_route_waddr        (ext_route_waddr),
        .ext_route_rden         (ext_route_rden),
        .ext_route_rdata        ({22'h0, ext_route[ext_route_raddr]}),
        .ext_route_rdatavalid   (rd_valid),
        .ext_route_raddr        (ext_route_raddr),
        .sw_route_wren          (sw_route_wren),
        .sw_route_wdata         (sw_route_wdata),
        .sw_route_wstrb         (sw_route_wstrb),
        .sw_route_waddr         (sw_route_waddr),
        .sw_route_rden          (sw_route_rden),
        .sw_route_rdata         ({22'h0, sw_route[sw_route_raddr]}),
        .sw_route_rdatavalid    (rd_valid),
        .sw_route_raddr         (sw_route_raddr),
        .active_route_rden      (active_route_rden),
        .active_route_rdata     (active_route_value),
        .active_route_rdatavalid(rd_valid),
        .active_route_raddr     (active_route_raddr),
        .sent_rden              (sent_rden),
        .sent_rdata             (sent[32*sent_raddr+:32]),
        .sent_rdatavalid        (rd_valid),
        .sent_raddr             (sent_raddr)
    );

    // Read data comes straight from the state, addressed by *_raddr, which
    // is valid from the clock after the read strobe; rdatavalid follows the
    // strobe by that one clock.
    always_ff @(posedge clk) begin
        if (!reset_n) begin
            rd_valid <= 1'b0;
        end else begin
            rd_valid <= info_rden || status_rden || src_level_rden || sw_level_rden ||
                events_rden || resyncs_rden || ext_route_rden || sw_route_rden ||
                active_route_rden || sent_rden;
        end
    end

    // Configuration writes, each only in its enabled byte lanes. Routes and
    // levels past the configured counts read 0 and ignore writes.
    always_ff @(posedge clk) begin
        if (!reset_n) begin
            sw_level <= '0;
            for (int e = 0; e < 8; e++) begin
                ext_route[e] <= (e < int'(EXT_SOURCES)) ?
                    {1'b0, EXT_EN_RESET[e], EXT_IRQ_RESET[8*e+:8]} : '0;
            end
            for (int n = 0; n < 16; n++) sw_route[n] <= '0;
        end else begin
            if (sw_level_wren) begin
                sw_level <=
                    16'((({16'h0, sw_level} & ~be_mask(sw_level_wstrb)) |
                         (sw_level_wdata & be_mask(sw_level_wstrb))) & (32'h1 << SW_IRQS) - 32'h1);
            end
            if (ext_route_wren && 32'(ext_route_waddr) < 32'(EXT_SOURCES)) begin
                ext_route[ext_route_waddr] <=
                    10'((({22'h0, ext_route[ext_route_waddr]} & ~be_mask(ext_route_wstrb)) |
                         (ext_route_wdata & be_mask(ext_route_wstrb))));
            end
            if (sw_route_wren && 32'(sw_route_waddr) < 32'(SW_IRQS)) begin
                sw_route[sw_route_waddr] <=
                    10'((({22'h0, sw_route[sw_route_waddr]} & ~be_mask(sw_route_wstrb)) |
                         (sw_route_wdata & be_mask(sw_route_wstrb))));
            end
        end
    end

    // ---------------------------------------------------------------------
    // SignalTap debug port. Synthesis removes it unless something taps it.
    // ---------------------------------------------------------------------
    assign dbg_bus = {
        8'h0,
        edge_shared,
        |mv,
        |epend,
        irq_evt_resync,
        irq_evt_hold,
        irq_evt_ready,
        irq_evt_index,
        offer_valid,
        ptr,
        irq_evt_data,
        s_lvl
    };
    always_ff @(posedge clk) begin
        if (!reset_n) dbg_trig <= 1'b0;
        else dbg_trig <= irq_evt_resync || (shared_edge_here && !edge_shared);
    end

endmodule

`default_nettype wire
