`timescale 1 ps / 1 ps
`default_nettype none

// Avalon-MM agent to AXI4-Lite manager, for a generated csr-gen register block
// (csr-gen 1.0.0 generates AXI4-Lite RTL only).
//
// One command at a time. waitrequest is low only while the bridge is idle, out
// of reset (Avalon Interface Specifications, Table 9: an agent should assert
// waitrequest in reset) and, for a mapped command, the AXI address channel is
// ready, so a command is accepted on the clock it is handed to AXI:
//   - read: AR is presented with the Avalon read and handshakes on the
//     accepting clock (the block is idle, so ARREADY is high). The R beat is
//     returned as readdata with readdatavalid on the next clock;
//   - write: AW handshakes on the accepting clock and the write data is
//     captured. W is presented from the next clock, then B is taken.
// waitrequest stays high from acceptance until the response, so every
// readdatavalid answers the read accepted before it, at least one clock later.
//
// ADDR_W must be at least AXI_ADDR_W. Address bits at and above AXI_ADDR_W
// select no register: such a read returns
// 0 on the next clock and such a write is dropped, with no AXI transaction.
// AXI error responses are not reported; the block returns 0 for an unmapped
// read.
module espi_avmm_axil #(
    parameter int unsigned ADDR_W     = 10,
    parameter int unsigned AXI_ADDR_W = 9
) (
    input wire clk,
    input wire reset_n,

    input  wire  [ADDR_W-1:0] avs_address,
    input  wire               avs_read,
    input  wire               avs_write,
    input  wire  [      31:0] avs_writedata,
    input  wire  [       3:0] avs_byteenable,
    output logic              avs_waitrequest,
    output logic [      31:0] avs_readdata,
    output logic              avs_readdatavalid,

    output logic [AXI_ADDR_W-1:0] m_axi_awaddr,
    output logic                  m_axi_awvalid,
    input  wire                   m_axi_awready,
    output logic [          31:0] m_axi_wdata,
    output logic [           3:0] m_axi_wstrb,
    output logic                  m_axi_wvalid,
    input  wire                   m_axi_wready,
    input  wire  [           1:0] m_axi_bresp,
    input  wire                   m_axi_bvalid,
    output logic                  m_axi_bready,
    output logic [AXI_ADDR_W-1:0] m_axi_araddr,
    output logic                  m_axi_arvalid,
    input  wire                   m_axi_arready,
    input  wire  [          31:0] m_axi_rdata,
    input  wire  [           1:0] m_axi_rresp,
    input  wire                   m_axi_rvalid,
    output logic                  m_axi_rready
);

    typedef enum logic [1:0] {
        IDLE,
        READ,
        WRITE_DATA,
        WRITE_RESP
    } state_t;

    state_t state;

    wire idle = reset_n && state == IDLE;
    // With ADDR_W == AXI_ADDR_W every address is a register address (the
    // slice above AXI_ADDR_W would be reversed).
    wire mapped;
    if (ADDR_W > AXI_ADDR_W) begin : g_unmapped_bits
        assign mapped = avs_address[ADDR_W-1:AXI_ADDR_W] == '0;
    end else begin : g_all_mapped
        assign mapped = 1'b1;
    end

    assign avs_waitrequest = !idle || (mapped && avs_read && !m_axi_arready) ||
        (mapped && avs_write && !avs_read && !m_axi_awready);

    assign m_axi_araddr = avs_address[AXI_ADDR_W-1:0];
    assign m_axi_arvalid = idle && avs_read && mapped;
    assign m_axi_rready = state == READ;

    assign m_axi_awaddr = avs_address[AXI_ADDR_W-1:0];
    assign m_axi_awvalid = idle && avs_write && !avs_read && mapped;
    assign m_axi_wvalid = state == WRITE_DATA;
    assign m_axi_bready = state == WRITE_RESP;

    always_ff @(posedge clk) begin
        if (!reset_n) begin
            state <= IDLE;
            avs_readdata <= '0;
            avs_readdatavalid <= 1'b0;
            m_axi_wdata <= '0;
            m_axi_wstrb <= '0;
        end else begin
            avs_readdatavalid <= 1'b0;
            case (state)
                IDLE: begin
                    if (avs_read && !mapped) begin
                        avs_readdata <= '0;
                        avs_readdatavalid <= 1'b1;
                    end else if (m_axi_arvalid && m_axi_arready) begin
                        state <= READ;
                    end else if (m_axi_awvalid && m_axi_awready) begin
                        m_axi_wdata <= avs_writedata;
                        m_axi_wstrb <= avs_byteenable;
                        state <= WRITE_DATA;
                    end
                end
                READ: begin
                    if (m_axi_rvalid) begin
                        avs_readdata <= m_axi_rdata;
                        avs_readdatavalid <= 1'b1;
                        state <= IDLE;
                    end
                end
                WRITE_DATA: if (m_axi_wready) state <= WRITE_RESP;
                WRITE_RESP: if (m_axi_bvalid) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire
