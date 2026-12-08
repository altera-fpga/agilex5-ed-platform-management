`timescale 1 ps / 1 ps
`default_nettype none

// Peripheral-memory responder (H08). See docs/user/peripheral_mem.md.
//
// mem: Avalon-MM agent for the eSPI Target's pc_mem initiator, addressed by
// the host physical address (32-bit, bytes). Inside the window HOST_BASE to
// HOST_BASE + SPAN - 1 it is the Avenue City absence personality: every read
// returns zero, every write is accepted and ignored, both with an OKAY
// response. Outside it, a read returns 0xFFFFFFFF and every access a
// DECODEERROR response, which the Target turns into NON_FATAL_ERROR or an
// unsuccessful completion. One access at a time: waitrequest is high while
// one is outstanding, and the response comes LATENCY clocks after it is
// accepted.
//
// csr: READ_COUNT, WRITE_COUNT, OUTSIDE_COUNT (saturating), LAST_ADDR, and
// CLEAR; PROFILE, HOST_BASE and SPAN read back the parameters.
module peripheral_mem #(
    parameter logic        [31:0] HOST_BASE = 32'hF681_0000,
    parameter int unsigned        SPAN      = 32'h0001_0000,
    // Clocks from an accepted access to its response (at least 1).
    parameter int unsigned        LATENCY   = 1
) (
    input wire clk,
    input wire reset_n,

    input  wire  [31:0] mem_address,
    input  wire         mem_read,
    input  wire         mem_write,
    input  wire  [31:0] mem_writedata,
    input  wire  [ 3:0] mem_byteenable,
    output logic [31:0] mem_readdata,
    output logic        mem_waitrequest,
    output logic        mem_readdatavalid,
    output logic [ 1:0] mem_response,
    output logic        mem_writeresponsevalid,

    input  wire  [ 6:0] csr_address,
    input  wire         csr_read,
    input  wire         csr_write,
    input  wire  [31:0] csr_writedata,
    input  wire  [ 3:0] csr_byteenable,
    output logic [31:0] csr_readdata,
    output logic        csr_waitrequest,
    output logic        csr_readdatavalid,

    // SignalTap debug port (docs/user: section Debug). dbg_bus is a fixed bit map
    // of the IP's state; dbg_trig pulses for one clock on its main error.
    output logic [47:0] dbg_bus,
    output logic        dbg_trig
);

    localparam int unsigned LAT = (LATENCY < 1) ? 1 : LATENCY;
    localparam int LAT_W = $clog2(LAT + 1);

    if (SPAN == 0) begin : g_bad_span
        $error("peripheral_mem: SPAN must be at least 1");
    end

    //==========================================================================
    // mem agent
    //==========================================================================
    // Inside [HOST_BASE, HOST_BASE + SPAN), computed in 33 bits so a window
    // that ends at 4 GiB does not wrap.
    wire [32:0] window_end = {1'b0, HOST_BASE} + 33'(SPAN);
    wire in_window = {1'b0, mem_address} >= {1'b0, HOST_BASE} && {1'b0, mem_address} < window_end;

    logic busy;
    logic busy_read;
    logic busy_inside;
    logic [LAT_W-1:0] wait_cnt;
    wire accept = (mem_read || mem_write) && !busy;
    assign mem_waitrequest = busy || !reset_n;

    logic [31:0] read_count;
    logic [31:0] write_count;
    logic [31:0] outside_count;
    logic [31:0] last_addr;
    logic clear;

    always_ff @(posedge clk) begin
        if (!reset_n) begin
            busy <= 1'b0;
            busy_read <= 1'b0;
            busy_inside <= 1'b0;
            wait_cnt <= '0;
            mem_readdatavalid <= 1'b0;
            mem_writeresponsevalid <= 1'b0;
            mem_readdata <= '0;
            mem_response <= 2'b00;
        end else begin
            mem_readdatavalid <= 1'b0;
            mem_writeresponsevalid <= 1'b0;
            if (accept) begin
                busy <= 1'b1;
                busy_read <= mem_read;
                busy_inside <= in_window;
                wait_cnt <= LAT_W'(LAT - 1);
            end else if (busy) begin
                if (wait_cnt == '0) begin
                    busy <= 1'b0;
                    mem_readdatavalid <= busy_read;
                    mem_writeresponsevalid <= !busy_read;
                    mem_readdata <= busy_inside ? 32'h0000_0000 : 32'hFFFF_FFFF;
                    mem_response <= busy_inside ? 2'b00 : 2'b11;
                end else begin
                    wait_cnt <= wait_cnt - 1'b1;
                end
            end
        end
    end

    // Counters. A CLEAR and an access on the same clock leave the access
    // counted.
    always_ff @(posedge clk) begin
        if (!reset_n) begin
            read_count <= '0;
            write_count <= '0;
            outside_count <= '0;
            last_addr <= '0;
        end else begin
            if (clear) begin
                read_count <= '0;
                write_count <= '0;
                outside_count <= '0;
                last_addr <= '0;
            end
            if (accept) begin
                last_addr <= mem_address;
                if (!in_window)
                    outside_count <= clear ? 32'd1 : outside_count + (outside_count != '1);
                else if (mem_read) read_count <= clear ? 32'd1 : read_count + (read_count != '1);
                else write_count <= clear ? 32'd1 : write_count + (write_count != '1);
            end
        end
    end

    //==========================================================================
    // CSRs
    //==========================================================================
    logic [5:0] axi_awaddr;
    logic axi_awvalid;
    logic axi_awready;
    logic [31:0] axi_wdata;
    logic [3:0] axi_wstrb;
    logic axi_wvalid;
    logic axi_wready;
    logic [1:0] axi_bresp;
    logic axi_bvalid;
    logic axi_bready;
    logic [5:0] axi_araddr;
    logic axi_arvalid;
    logic axi_arready;
    logic [31:0] axi_rdata;
    logic [1:0] axi_rresp;
    logic axi_rvalid;
    logic axi_rready;
    logic profile_rden, profile_rdatavalid;
    logic host_base_rden, host_base_rdatavalid;
    logic span_rden, span_rdatavalid;
    logic read_count_rden, read_count_rdatavalid;
    logic write_count_rden, write_count_rdatavalid;
    logic last_addr_rden, last_addr_rdatavalid;
    logic outside_count_rden, outside_count_rdatavalid;
    logic clear_wren;
    logic [31:0] clear_wdata;
    logic [3:0] clear_wstrb;

    espi_avmm_axil #(
        .ADDR_W    (7),
        .AXI_ADDR_W(6)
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

    peripheral_mem_csr u_csr (
        .clk                     (clk),
        .rst                     (!reset_n),
        .s_axi_awaddr            (axi_awaddr),
        .s_axi_awvalid           (axi_awvalid),
        .s_axi_awready           (axi_awready),
        .s_axi_wdata             (axi_wdata),
        .s_axi_wstrb             (axi_wstrb),
        .s_axi_wvalid            (axi_wvalid),
        .s_axi_wready            (axi_wready),
        .s_axi_bresp             (axi_bresp),
        .s_axi_bvalid            (axi_bvalid),
        .s_axi_bready            (axi_bready),
        .s_axi_araddr            (axi_araddr),
        .s_axi_arvalid           (axi_arvalid),
        .s_axi_arready           (axi_arready),
        .s_axi_rdata             (axi_rdata),
        .s_axi_rresp             (axi_rresp),
        .s_axi_rvalid            (axi_rvalid),
        .s_axi_rready            (axi_rready),
        .profile_rden            (profile_rden),
        .profile_rdata           (32'h0),
        .profile_rdatavalid      (profile_rdatavalid),
        .host_base_rden          (host_base_rden),
        .host_base_rdata         (HOST_BASE),
        .host_base_rdatavalid    (host_base_rdatavalid),
        .span_rden               (span_rden),
        .span_rdata              (32'(SPAN)),
        .span_rdatavalid         (span_rdatavalid),
        .read_count_rden         (read_count_rden),
        .read_count_rdata        (read_count),
        .read_count_rdatavalid   (read_count_rdatavalid),
        .write_count_rden        (write_count_rden),
        .write_count_rdata       (write_count),
        .write_count_rdatavalid  (write_count_rdatavalid),
        .last_addr_rden          (last_addr_rden),
        .last_addr_rdata         (last_addr),
        .last_addr_rdatavalid    (last_addr_rdatavalid),
        .clear_wren              (clear_wren),
        .clear_wdata             (clear_wdata),
        .clear_wstrb             (clear_wstrb),
        .outside_count_rden      (outside_count_rden),
        .outside_count_rdata     (outside_count),
        .outside_count_rdatavalid(outside_count_rdatavalid)
    );

    // External registers answer the clock after their read strobe.
    always_ff @(posedge clk) begin
        if (!reset_n) begin
            profile_rdatavalid <= 1'b0;
            host_base_rdatavalid <= 1'b0;
            span_rdatavalid <= 1'b0;
            read_count_rdatavalid <= 1'b0;
            write_count_rdatavalid <= 1'b0;
            last_addr_rdatavalid <= 1'b0;
            outside_count_rdatavalid <= 1'b0;
        end else begin
            profile_rdatavalid <= profile_rden;
            host_base_rdatavalid <= host_base_rden;
            span_rdatavalid <= span_rden;
            read_count_rdatavalid <= read_count_rden;
            write_count_rdatavalid <= write_count_rden;
            last_addr_rdatavalid <= last_addr_rden;
            outside_count_rdatavalid <= outside_count_rden;
        end
    end
    assign clear = clear_wren && clear_wstrb[0] && clear_wdata[0];

    // ---------------------------------------------------------------------
    // SignalTap debug port. Synthesis removes it unless something taps it.
    // ---------------------------------------------------------------------
    assign dbg_bus = {12'h0, busy_inside, busy_read, busy, mem_write, last_addr[31:0]};
    always_ff @(posedge clk) begin
        if (!reset_n) dbg_trig <= 1'b0;
        else dbg_trig <= accept && !in_window;
    end

endmodule

`default_nettype wire
