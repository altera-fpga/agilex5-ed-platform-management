`timescale 1 ps / 1 ps
`default_nettype none

`include "espi_header.iv"

module espi_pc_channel #(
    parameter     DEVICE_FAMILY    = "MAX 10 FPGA",
    parameter     PC_TXFIFO_SIZE   = 2048,
    parameter     PC_TXFIFO_WIDTHU = 11,
    parameter     PC_RXFIFO_SIZE   = 2048,
    parameter     PC_RXFIFO_WIDTHU = 11,
    parameter     HDRBYTE_ARR      = 3,
    parameter     DATABYTE_ARR     = 2,
    // 1: a short memory read is answered DEFER and its completion queued in
    // the PC TX FIFO (as the Avenue City capture shows). 0: answered ACCEPT
    // with its data after WAIT_STATEs.
    parameter bit MEM_DEFER_EN     = 1'b1
) (
    input  wire         clk,
    input  wire         reset_n,
    input  wire         pltrst_n,
    input  wire         pec_mismatch,
    input  wire         pc_error_condition,
    input  wire         flush_pc_fifo,
    input  wire         pc_channel_reset,
    input  wire         stop_det,
    input  wire         pc_channel_en,
    input  wire         read_pc_rxfifo,
    input  wire         read_np_rxfifo,
    input  wire  [ 7:0] txfifo_wdata,
    input  wire  [ 1:0] rx_hdr_array_cnt,
    input  wire  [ 2:0] rx_data_array_cnt,
    input  wire  [ 7:0] header_byte              [ HDRBYTE_ARR],
    input  wire  [ 7:0] data_byte                [DATABYTE_ARR],
    input  wire  [ 7:0] command_byte,
    input  wire         rx_detect_data,
    input  wire         rx_detect_header,
    input  wire         rx_detect_header_end,
    input  wire         rx_detect_data_end,
    input  wire         rx_detect_crc_end,
    input  wire         rx_detect_command,
    input  wire         tx_gen_command,
    input  wire         tx_gen_header,
    input  wire         tx_gen_data,
    input  wire         spiclk_cnt_done_hl,
    input  wire         spiclk_cnt_done_lh,
    input  wire         detect_put_np_rxfifo,
    input  wire         detect_put_pc_rxfifo,
    input  wire         detect_get_np_txfifo,
    input  wire         detect_get_pc_txfifo,
    input  wire         detect_iord_short,
    input  wire         detect_iowr_short,
    input  wire         write_pc_txfifo,
    input  wire         write_np_txfifo,
    output logic        pc_free,
    output logic        np_free,
    output logic        pc_rxfifo_avail,
    output logic        np_rxfifo_avail,
    output logic        pc_channel_ready,
    output logic [ 7:0] pc_rxfifo_rdata,
    output logic [ 7:0] np_rxfifo_rdata,
    output logic [ 7:0] txfifo_rdata,
    output logic        invalid_ioport_addr,
    output logic        get_pc_txfifo,
    output logic        get_np_txfifo,
    output logic        mem_accept_now,
    output logic        set_pc_tx_avail,
    output logic        pc_io_read,
    output logic        pc_io_write,
    output logic [31:0] pc_io_wdata,
    input  wire  [ 7:0] pc_io_rdata,
    input  wire         pc_io_waitrequest,
    input  wire         pc_io_readdatavalid,
    output logic        pc_io_busy,
    // This command waits for the pc_io access: busy, and the command is a
    // short I/O or short memory cycle. Any other command (GET_STATUS, say)
    // must not wait on, or be failed by, an earlier access still finishing
    // (Phase 4: it was answered NON_FATAL_ERROR).
    output logic        pc_io_wait,
    input  wire         pc_io_giveup,
    output logic [15:0] pc_io_address,
    // pc_mem: Avalon-MM memory initiator for short MEMRD32/MEMWR32.
    output logic [31:0] pc_mem_address,
    output logic        pc_mem_read,
    output logic        pc_mem_write,
    output logic [31:0] pc_mem_writedata,
    output logic [ 3:0] pc_mem_byteenable,
    input  wire  [31:0] pc_mem_readdata,
    input  wire         pc_mem_waitrequest,
    input  wire         pc_mem_readdatavalid,
    input  wire  [ 1:0] pc_mem_response,
    input  wire         pc_mem_writeresponsevalid,
    //----------------- configurable ports ------------------------------
    output logic [31:0] pc_port_data
);

    logic
        channel_reset_n,
        put_pc_rxfifo,
        get_pc_rxfifo,
        put_np_rxfifo,
        get_np_rxfifo,
        pc_txfifo_empty,
        np_txfifo_empty;
    logic drain_np;
    logic
        pc_rxfifo_full,
        pc_rxfifo_empty,
        pc_txfifo_full,
        np_rxfifo_full,
        np_rxfifo_empty,
        np_txfifo_full;
    logic [7:0] pc_rxfifo_wdata, np_rxfifo_wdata, pc_txfifo_rdata, np_txfifo_rdata;
    logic boot_put;
    logic boot_active;
    logic [7:0] boot_byte;
    logic [7:0] boot_length;
    logic [3:0] boot_index;
    logic boot_ok;
    logic [7:0] cpl_bytes[4];
    // Short I/O of 2 or 4 bytes: one pc_io byte access per byte, at the
    // port, port+1, ..., one after the other. io_k is the byte of the current
    // access and io_left the accesses still to issue. A read's bytes are
    // assembled in port_bytes, the response data.
    logic [7:0] port_bytes[4];
    logic [1:0] io_k;
    logic [1:0] io_left;
    logic [2:0] wr_seen;
    wire [2:0] io_len = command_byte[1] ? 3'd4 : command_byte[0] ? 3'd2 : 3'd1;
    logic pc_io_pending;
    logic pc_io_error;
    wire [15:0] io_addr = {header_byte[0], header_byte[1]};
    // Every short I/O address is a platform address. The client on pc_io decides
    // the payload. No 0x2E, 0x3F8, or 0xCA2 compare remains in this IP.
    // Short memory commands are 0100_1WLL (W write, LL the length code; 2'b10
    // is reserved). Each is one pc_mem access with byte enables from its
    // length and address; one that crosses a 32-bit word is not issued and
    // fails (NON_FATAL_ERROR, or an unsuccessful completion when deferred).
    // They never enter the RX FIFOs.
    wire mem_short = command_byte[7:3] == 5'b01001 && command_byte[1:0] != 2'b10;
    wire mem_wr = command_byte[2];
    wire wr_byte_done = (detect_iowr_short || (mem_short && mem_wr)) && rx_detect_data &&
        spiclk_cnt_done_hl;
    wire [31:0] mem_addr = {header_byte[0], header_byte[1], header_byte[2], header_byte[3]};
    wire mem_cross = {1'b0, mem_addr[1:0]} + io_len > 3'd4;
    wire [3:0] mem_be = (io_len == 3'd4) ? 4'hF : (io_len == 3'd2) ? (4'h3 << mem_addr[1:0]) :
        (4'h1 << mem_addr[1:0]);
    logic mem_pending;
    logic mem_error;
    logic [1:0] mem_lane;
    logic [2:0] mem_len_q;
    // A deferred read has completed: build its completion.
    logic mem_cpl;
    logic mem_cpl_ok;
    wire mem_busy = pc_mem_read || pc_mem_write || mem_pending;
    // A deferred read's result is held privately until its command is
    // accepted (the command CRC good: mem_cmd_ok); a rejected or aborted
    // command (mem_cmd_bad) discards it and releases NP_FREE. mem_rd_bytes
    // keeps the read bytes from the valid edge, since the frame (and
    // port_bytes) may end first.
    logic mem_cpl_pend;
    logic mem_cpl_pend_ok;
    logic mem_cmd_ok;
    logic mem_cmd_bad;
    logic [7:0] mem_rd_bytes[4];
    // The access in flight was abandoned: its command was given up
    // (NON_FATAL_ERROR after the WAIT_STATE allowance) or its frame ended
    // first. The Host has its answer, so the late result is discarded, with
    // no completion and no error for a later command, as the access retires.
    logic mem_abandoned;
    wire mem_retire = mem_pending && (pc_mem_readdatavalid || pc_mem_writeresponsevalid);
    wire mem_drop = mem_abandoned || pc_io_giveup;
    // A short read answered at once (ACCEPT mode) is not deferred.
    assign mem_accept_now = mem_short && !mem_wr && !MEM_DEFER_EN;


    assign txfifo_rdata = detect_get_pc_txfifo ? pc_txfifo_rdata :
                        detect_get_np_txfifo ? np_txfifo_rdata : {8{1'b0}};
    assign channel_reset_n = reset_n && pltrst_n && ~pc_channel_reset;
    assign put_pc_rxfifo = (detect_put_pc_rxfifo && !mem_short && spiclk_cnt_done_hl && (rx_detect_command || rx_detect_header || rx_detect_data));
    assign pc_rxfifo_wdata = (rx_detect_command && spiclk_cnt_done_hl) ? command_byte :
                           (rx_detect_header && spiclk_cnt_done_hl) ? header_byte[rx_hdr_array_cnt] :
                             (rx_detect_data && spiclk_cnt_done_hl) ? data_byte[rx_data_array_cnt] : {8{1'b0}};
    assign put_np_rxfifo = (detect_put_np_rxfifo && !mem_short && spiclk_cnt_done_hl && (rx_detect_command || rx_detect_header));
    assign np_rxfifo_wdata = (rx_detect_command && spiclk_cnt_done_hl) ? command_byte :
                           (rx_detect_header && spiclk_cnt_done_hl) ? header_byte[rx_hdr_array_cnt] : {8{1'b0}};
    // The response byte of a short I/O read is the pc_io read data.
    assign pc_port_data = {port_bytes[3], port_bytes[2], port_bytes[1], port_bytes[0]};

    // NP_FREE: the non-posted RX FIFO is empty, and no deferred memory read is
    // waiting for its completion to be fetched (as the Avenue City capture
    // shows: 0x0015 after a deferred read).
    logic np_free_fifo;
    logic np_defer_hold;
    logic np_defer_cpl;
    assign np_free = np_free_fifo && !np_defer_hold;
    always_ff @(posedge clk) begin
        if (!channel_reset_n) begin
            np_free_fifo <= 1'b1;  // during reset, empty is high, hence np_free is 1
        end else begin
            if (np_rxfifo_empty) begin
                np_free_fifo <= 1'b1;
            end else if (np_rxfifo_avail) begin
                np_free_fifo <= 1'b0;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!channel_reset_n) begin
            pc_free <= 1'b1;  // during reset, empty is high, hence pc_free is 1
        end else begin
            if (pc_rxfifo_empty) begin
                pc_free <= 1'b1;
            end else if (pc_rxfifo_avail) begin
                pc_free <= 1'b0;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!channel_reset_n) begin
            np_rxfifo_avail <= 1'b0;
        end else begin
            if (detect_put_np_rxfifo && !mem_short && rx_detect_crc_end && ~pc_error_condition && ~pec_mismatch) begin
                np_rxfifo_avail <= 1'b1;
            end else if (np_rxfifo_empty) begin
                np_rxfifo_avail <= 1'b0;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!channel_reset_n) begin
            pc_rxfifo_avail <= 1'b0;
        end else begin
            if (detect_put_pc_rxfifo && !mem_short && rx_detect_crc_end && ~pc_error_condition && ~pec_mismatch) begin
                pc_rxfifo_avail <= 1'b1;
            end else if (pc_rxfifo_empty) begin
                pc_rxfifo_avail <= 1'b0;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!channel_reset_n) begin
            pc_channel_ready <= 1'b0;
        end else begin
            pc_channel_ready <= pc_channel_en;
        end
    end

    // Every port is forwarded to pc_io, so no address is invalid. The NON_FATAL
    // path is used when the pc_io client does not answer in time (T1).
    assign invalid_ioport_addr = pc_io_error;

    // The response bytes of a short I/O read are the pc_io read data, each
    // taken on readdatavalid.
    always_ff @(posedge clk) begin
        if (!channel_reset_n) begin
            for (int i = 0; i < 4; i++) port_bytes[i] <= 8'h00;
        end else if (pc_io_readdatavalid && pc_io_pending) begin
            port_bytes[io_k] <= pc_io_rdata;
        end else if (pc_mem_readdatavalid && mem_pending) begin
            for (int i = 0; i < 4; i++)
            port_bytes[i] <= (3'(i) < mem_len_q) ? pc_mem_readdata[8*(2'(i)+mem_lane)+:8] : 8'h00;
        end else if (stop_det) begin
            for (int i = 0; i < 4; i++) port_bytes[i] <= 8'h00;
        end
    end

    // Data bytes of the short write received so far.
    always_ff @(posedge clk) begin
        if (!channel_reset_n || stop_det) wr_seen <= '0;
        else if (wr_byte_done) wr_seen <= wr_seen + 3'd1;
    end

    // T1: pc_io is an Avalon-MM style initiator. A short I/O read is presented
    // from header end, a write from its last data byte, each until
    // pc_io_waitrequest is low; a 2- or 4-byte cycle continues with the next
    // byte at the next port as each access completes. A read's byte comes with pc_io_readdatavalid. If the access is not
    // done within the WAIT_STATEs the controller allows, pc_io_error makes the
    // response NON_FATAL_ERROR with no data (through the invalid_ioport_addr
    // path); the access is still completed on the bus and its data dropped. A short I/O
    // that arrives while an earlier access is still busy is not issued: it is
    // answered NON_FATAL_ERROR (launch_blocked), so it never gets an ACCEPT
    // or DEFER for an access that did not happen.
    assign pc_io_busy = pc_io_read || pc_io_write || pc_io_pending || io_left != 2'd0 || mem_busy;
    assign pc_io_wait = pc_io_busy && (detect_iord_short || detect_iowr_short || mem_short);
    wire launch_blocked = pc_io_busy && (
        (detect_iord_short && rx_detect_header_end) ||
        (detect_iowr_short && wr_byte_done && wr_seen == io_len - 3'd1) ||
        (mem_short && !mem_wr && rx_detect_header_end) ||
        (mem_short && mem_wr && wr_byte_done && wr_seen == io_len - 3'd1));
    always_ff @(posedge clk) begin
        if (!channel_reset_n) begin
            pc_io_read <= 1'b0;
            pc_io_write <= 1'b0;
            pc_io_wdata <= 32'h0;
            pc_io_pending <= 1'b0;
            pc_io_address <= 16'h0000;
            io_k <= '0;
            io_left <= '0;
        end else begin
            if (pc_io_read && !pc_io_waitrequest) begin
                pc_io_read <= 1'b0;
                pc_io_pending <= 1'b1;
            end
            if (pc_io_write && !pc_io_waitrequest) begin
                pc_io_write <= 1'b0;
                // Next byte of a 2- or 4-byte write. Not once the frame has
                // ended: its data bytes are cleared then.
                if (io_left != 2'd0 && !pc_io_error && !pc_io_giveup && !stop_det) begin
                    pc_io_write <= 1'b1;
                    pc_io_wdata <= {24'h0, data_byte[io_k+2'd1]};
                    pc_io_address <= pc_io_address + 16'h1;
                    io_k <= io_k + 2'd1;
                    io_left <= io_left - 2'd1;
                end else begin
                    io_left <= '0;
                end
            end
            if (pc_io_readdatavalid) begin
                pc_io_pending <= 1'b0;
                // Next byte of a 2- or 4-byte read (not after the frame ended).
                if (io_left != 2'd0 && !pc_io_error && !pc_io_giveup && !stop_det) begin
                    pc_io_read <= 1'b1;
                    pc_io_address <= pc_io_address + 16'h1;
                    io_k <= io_k + 2'd1;
                    io_left <= io_left - 2'd1;
                end else begin
                    io_left <= '0;
                end
            end
            if (detect_iord_short && rx_detect_header_end && !pc_io_busy) begin
                pc_io_read <= 1'b1;
                pc_io_address <= io_addr;
                io_k <= '0;
                io_left <= 2'(io_len - 3'd1);
            end else if (detect_iowr_short && wr_byte_done && wr_seen == io_len - 3'd1 &&
                         !pc_io_busy) begin
                pc_io_write <= 1'b1;
                pc_io_wdata <= {24'h0, data_byte[0]};
                pc_io_address <= io_addr;
                io_k <= '0;
                io_left <= 2'(io_len - 3'd1);
            end
            // A timed-out 2- or 4-byte cycle, or one whose frame ended (CS#
            // high before its response), issues no more accesses; the one
            // already presented on pc_io still finishes.
            if (pc_io_giveup || stop_det) io_left <= '0;
        end
    end

    // A failed memory access (an error response, or one that would cross a
    // word) answers NON_FATAL_ERROR, except a deferred read, whose failure is
    // its unsuccessful completion.
    always_ff @(posedge clk) begin
        if (!channel_reset_n) pc_io_error <= 1'b0;
        else if (pc_io_giveup || launch_blocked) pc_io_error <= 1'b1;
        else if (stop_det) pc_io_error <= 1'b0;  // before the last command's mem_error
        else if (mem_error && !(MEM_DEFER_EN && !mem_wr)) pc_io_error <= 1'b1;
    end

    // pc_mem: a read from the end of the address, a write from its last data
    // byte, each held until waitrequest is low, then waiting for
    // readdatavalid or writeresponsevalid.
    always_ff @(posedge clk) begin
        if (!channel_reset_n) begin
            pc_mem_read <= 1'b0;
            pc_mem_write <= 1'b0;
            pc_mem_address <= '0;
            pc_mem_writedata <= '0;
            pc_mem_byteenable <= '0;
            mem_pending <= 1'b0;
            mem_error <= 1'b0;
            mem_lane <= '0;
            mem_len_q <= '0;
            mem_cpl <= 1'b0;
            mem_cpl_ok <= 1'b0;
            np_defer_hold <= 1'b0;
            np_defer_cpl <= 1'b0;
            mem_cpl_pend <= 1'b0;
            mem_cpl_pend_ok <= 1'b0;
            mem_cmd_ok <= 1'b0;
            mem_cmd_bad <= 1'b0;
            mem_abandoned <= 1'b0;
            for (int i = 0; i < 4; i++) mem_rd_bytes[i] <= 8'h00;
        end else begin
            mem_cpl <= 1'b0;
            if (mem_retire) mem_abandoned <= 1'b0;
            else if ((pc_io_giveup || stop_det) && mem_busy) mem_abandoned <= 1'b1;
            // The read command's CRC: accepted, or rejected (or the frame
            // ended before it was checked).
            if (mem_short && !mem_wr && rx_detect_crc_end && !mem_cmd_ok && !mem_cmd_bad) begin
                if (!pc_error_condition && !pec_mismatch) mem_cmd_ok <= 1'b1;
                else mem_cmd_bad <= 1'b1;
            end else if (stop_det && np_defer_hold && !mem_cmd_ok) begin
                mem_cmd_bad <= 1'b1;
            end
            // pc_io_giveup is registered from pc_io_busy, so it can come the
            // clock after the response that made the access no longer busy:
            // the read was still given up (NON_FATAL_ERROR), so that result
            // is dropped too.
            if (mem_cpl_pend && mem_cmd_ok && !pc_io_giveup) begin
                mem_cpl <= 1'b1;
                mem_cpl_ok <= mem_cpl_pend_ok;
                mem_cpl_pend <= 1'b0;
            end
            if (pc_io_giveup) mem_cpl_pend <= 1'b0;
            if (mem_cmd_bad) begin
                mem_cpl_pend <= 1'b0;
                if (!np_defer_cpl) np_defer_hold <= 1'b0;
            end
            // A deferred read holds NP_FREE low from its start until its
            // completion has been queued and fetched (the PC TX FIFO empties),
            // or until the read was given up (no completion).
            if (set_pc_tx_avail && np_defer_hold) np_defer_cpl <= 1'b1;
            if (np_defer_cpl && pc_txfifo_empty && !boot_active) begin
                np_defer_hold <= 1'b0;
                np_defer_cpl <= 1'b0;
            end
            if (np_defer_hold && pc_io_error && stop_det && !np_defer_cpl) np_defer_hold <= 1'b0;
            if (stop_det) mem_error <= 1'b0;
            if ((pc_mem_read || pc_mem_write) && !pc_mem_waitrequest) begin
                pc_mem_read <= 1'b0;
                pc_mem_write <= 1'b0;
                mem_pending <= 1'b1;
            end
            if (mem_retire) begin
                mem_pending <= 1'b0;
                // No completion follows an abandoned read: release NP_FREE.
                if (mem_drop && !np_defer_cpl) np_defer_hold <= 1'b0;
                if (pc_mem_response != 2'b00 && !mem_drop) mem_error <= 1'b1;
                if (pc_mem_readdatavalid) begin
                    for (int i = 0; i < 4; i++)
                    mem_rd_bytes[i] <= (3'(i) < mem_len_q) ?
                        pc_mem_readdata[8*(2'(i)+mem_lane)+:8] : 8'h00;
                end
                if (pc_mem_readdatavalid && MEM_DEFER_EN && !pc_io_error && !mem_drop) begin
                    mem_cpl_pend <= 1'b1;
                    mem_cpl_pend_ok <= pc_mem_response == 2'b00;
                end
            end
            if (mem_short && !mem_wr && rx_detect_header_end && !pc_io_busy) begin
                if (MEM_DEFER_EN) np_defer_hold <= 1'b1;
                mem_cmd_ok <= 1'b0;
                mem_cmd_bad <= 1'b0;
                mem_len_q <= io_len;
                mem_lane <= mem_addr[1:0];
                if (mem_cross) begin
                    mem_error <= 1'b1;
                    if (MEM_DEFER_EN) begin
                        mem_cpl_pend <= 1'b1;
                        mem_cpl_pend_ok <= 1'b0;
                    end
                end else begin
                    pc_mem_read <= 1'b1;
                    pc_mem_address <= {mem_addr[31:2], 2'b00};
                    pc_mem_byteenable <= mem_be;
                end
            end else if (mem_short && mem_wr && wr_byte_done && wr_seen == io_len - 3'd1 &&
                         !pc_io_busy) begin
                mem_len_q <= io_len;
                mem_lane <= mem_addr[1:0];
                if (mem_cross) begin
                    mem_error <= 1'b1;
                end else begin
                    pc_mem_write <= 1'b1;
                    pc_mem_address <= {mem_addr[31:2], 2'b00};
                    pc_mem_byteenable <= mem_be;
                    // The command's data bytes, in lanes from the address.
                    pc_mem_writedata <= {data_byte[3], data_byte[2], data_byte[1], data_byte[0]}
                        << (8 * mem_addr[1:0]);
                end
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!channel_reset_n) begin
            boot_active <= 1'b0;
            boot_index <= 4'h0;
            boot_put <= 1'b0;
            boot_byte <= 8'h00;
            boot_length <= 8'h00;
            set_pc_tx_avail <= 1'b0;
        end else begin
            boot_put <= 1'b0;
            set_pc_tx_avail <= 1'b0;
            // A deferred read's completion goes to the PC TX FIFO: a successful
            // completion with data (0x0F, the read bytes) or an unsuccessful
            // completion (0x0E, no data), then PC_AVAIL.
            if (!boot_active && mem_cpl) begin
                boot_active <= 1'b1;
                boot_index <= 4'h0;
                boot_length <= mem_cpl_ok ? {5'h0, mem_len_q} : 8'h00;
                for (int i = 0; i < 4; i++) cpl_bytes[i] <= mem_rd_bytes[i];
                boot_ok <= mem_cpl_ok;
            end else if (boot_active) begin
                boot_put <= 1'b1;
                if (boot_index == 4'h0) boot_byte <= boot_ok ? 8'h0F : 8'h0E;
                else if (boot_index == 4'h1) boot_byte <= 8'h00;
                else if (boot_index == 4'h2) boot_byte <= boot_length;
                else boot_byte <= cpl_bytes[boot_index[1:0]-2'd3];
                if (boot_index == (4'd2 + boot_length[3:0])) begin
                    boot_active <= 1'b0;
                    set_pc_tx_avail <= 1'b1;
                end
                boot_index <= boot_index + 4'd1;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!channel_reset_n) begin
            get_pc_rxfifo <= 1'b0;
        end else begin
            if (read_pc_rxfifo) begin
                get_pc_rxfifo <= 1'b1;
            end else begin
                get_pc_rxfifo <= 1'b0;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!channel_reset_n) begin
            drain_np <= 1'b0;
        end else if (detect_get_pc_txfifo && tx_gen_command) begin
            drain_np <= 1'b1;
        end else if (np_rxfifo_empty) begin
            drain_np <= 1'b0;
        end
    end

    always_ff @(posedge clk) begin
        if (!channel_reset_n) begin
            get_np_rxfifo <= 1'b0;
        end else begin
            if (read_np_rxfifo || (drain_np && !np_rxfifo_empty)) begin
                get_np_rxfifo <= 1'b1;
            end else begin
                get_np_rxfifo <= 1'b0;
            end
        end
    end

    assign get_pc_txfifo = (detect_get_pc_txfifo && spiclk_cnt_done_lh && (tx_gen_command || tx_gen_header || tx_gen_data) && ~pc_txfifo_empty);
    assign get_np_txfifo = (detect_get_np_txfifo && spiclk_cnt_done_lh && (tx_gen_command || tx_gen_header || tx_gen_data) && ~np_txfifo_empty);

    espi_fifo #(
        .DSIZE (8),
        .DEPTH (PC_RXFIFO_SIZE),
        .WIDTHU(PC_RXFIFO_WIDTHU),
        .FAMILY(DEVICE_FAMILY)
    ) pc_rxfifo_inst (
        .clk  (clk),
        .rst_n(channel_reset_n && ~flush_pc_fifo),
        .put  (put_pc_rxfifo),
        .get  (get_pc_rxfifo),
        .wdata(pc_rxfifo_wdata),
        .full (pc_rxfifo_full),
        .empty(pc_rxfifo_empty),
        .rdata(pc_rxfifo_rdata),
        .usedw()
    );

    espi_fifo #(
        .DSIZE (8),
        .DEPTH (PC_RXFIFO_SIZE),
        .WIDTHU(PC_RXFIFO_WIDTHU),
        .FAMILY(DEVICE_FAMILY)
    ) np_rxfifo_inst (
        .clk  (clk),
        .rst_n(channel_reset_n && ~flush_pc_fifo),
        .put  (put_np_rxfifo),
        .get  (get_np_rxfifo),
        .wdata(np_rxfifo_wdata),
        .full (np_rxfifo_full),
        .empty(np_rxfifo_empty),
        .rdata(np_rxfifo_rdata),
        .usedw()
    );

    espi_fifo #(
        .DSIZE (8),
        .DEPTH (PC_TXFIFO_SIZE),
        .WIDTHU(PC_TXFIFO_WIDTHU),
        .FAMILY(DEVICE_FAMILY)
    ) pc_txfifo_inst (
        .clk  (clk),
        .rst_n(channel_reset_n),
        .put  (write_pc_txfifo || boot_put),
        .get  (get_pc_txfifo),
        .wdata(boot_put ? boot_byte : txfifo_wdata),
        .full (pc_txfifo_full),
        .empty(pc_txfifo_empty),
        .rdata(pc_txfifo_rdata),
        .usedw()
    );

    espi_fifo #(
        .DSIZE (8),
        .DEPTH (PC_TXFIFO_SIZE),
        .WIDTHU(PC_TXFIFO_WIDTHU),
        .FAMILY(DEVICE_FAMILY)
    ) np_txfifo_inst (
        .clk  (clk),
        .rst_n(channel_reset_n),
        .put  (write_np_txfifo),
        .get  (get_np_txfifo),
        .wdata(txfifo_wdata),
        .full (np_txfifo_full),
        .empty(np_txfifo_empty),
        .rdata(np_txfifo_rdata),
        .usedw()
    );



endmodule

`default_nettype wire
