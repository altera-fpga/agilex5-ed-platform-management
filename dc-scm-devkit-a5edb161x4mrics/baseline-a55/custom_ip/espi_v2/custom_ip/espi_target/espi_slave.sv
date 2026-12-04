`timescale 1 ps / 1 ps
`default_nettype none

module espi_target #(
    parameter     DEVICE_FAMILY             = "MAX 10 FPGA",
    parameter     IO_MODE_RANGE             = 2'b00,
    parameter     OPEN_DRAIN_ALERT_EN       = 1'b0,
    parameter     MAX_FREQ_RANGE            = 3'b000,
    parameter     CHANNEL_SUPPORT           = 8'b00000001,
    parameter     MAX_PC_PAYLOAD_SIZE_RANGE = 3'b001,
    parameter     MAX_PC_READREQ_SIZE_RANGE = 3'b001,
    parameter     MAX_VW_COUNT_SUPPORTED    = 6'b000111,
    parameter     DWIDTH                    = 4,
    // 1: short memory reads are answered DEFER, their completion queued in
    // the PC TX FIFO; 0: ACCEPT with the data after WAIT_STATEs.
    parameter bit MEM_DEFER_EN              = 1'b1
) (
    input wire clk,
    input wire reset_n,

    // avalon protocol
    input  wire         avmm_write,
    input  wire         avmm_read,
    input  wire  [31:0] avmm_writedata,
    input  wire  [ 4:0] avmm_address,
    output logic [31:0] avmm_readdata,

    // interrupt
    output logic irq,

    // espi protocol
    input  wire               espi_clk,
    input  wire               espi_reset_n,
    input  wire               espi_cs_n,
    // T6: no tri-state inside the IP. The top level resolves each pin; a pin
    // that nothing drives reads 1.
    input  wire  [DWIDTH-1:0] espi_data_i,
    output logic [DWIDTH-1:0] espi_data_o,
    output logic [DWIDTH-1:0] espi_data_oe,
    output logic              espi_alert_n_o,
    output logic              espi_alert_n_oe,

    // conduit
    output logic            slp_s5_n,
    output logic            slp_s4_n,
    output logic            slp_s3_n,
    output logic            slp_a_n,
    output logic            slp_lan_n,
    output logic            slp_wlan_n,
    output logic            sus_warn_n,
    output logic            sus_pwrdn_ack,
    output logic            sus_stat_n,
    output logic            oob_rst_warn,
    output logic            host_rst_warn,
    output logic            smiout_n,
    output logic            nmiout_n,
    output logic            host_c10,
    output logic            pltrst_n,
    output logic      [7:0] pch_to_ec,
    // IRQ events (irq_mapper): see espi_vw_channel.
    input  wire             irq_evt_valid,
    input  wire             irq_evt_index,
    input  wire       [7:0] irq_evt_data,
    output logic            irq_evt_ready,
    output logic            irq_evt_hold,
    output logic            irq_evt_resync,
    output logic      [8:0] irq_evt_lost,
    // Generic virtual-wire groups (vw_gpio): requests to send, and the
    // Host-to-Target groups this IP does not decode.
    input  wire             vw_out_valid,
    input  wire       [7:0] vw_out_index,
    input  wire       [7:0] vw_out_data,
    output logic            vw_out_ready,
    output logic            vw_out_reset,
    output logic            vw_out_resync,
    output logic            vw_in_valid,
    output logic      [7:0] vw_in_index,
    output logic      [7:0] vw_in_data,
    input  wire logic [7:0] ec_to_pch,
    input  wire             slave_boot_load_done,
    input  wire             slave_boot_load_status,
    input  wire             error_fatal,
    input  wire             error_nonfatal,
    input  wire             sus_ack_n,
    input  wire             oob_rst_ack,
    input  wire             wake_n,
    input  wire             pme_n,
    input  wire             sci_n,
    input  wire             smi_n,
    input  wire             rcin_n,
    input  wire             host_rst_ack,
    input  wire             rsmrst_n,

    // host_adapter: short I/O client, Avalon-MM style (T1). A read or write is
    // held until host_adapter_waitrequest is low; a read's byte is
    // host_adapter_readdata[7:0] with host_adapter_readdatavalid. The address
    // is the x86 I/O port. While the client
    // must answer within the WAIT_STATEs the controller allows (General
    // Configuration [15:12]), or the response is NON_FATAL_ERROR. Memory
    // defer and accept are platform decisions.
    output logic [15:0] host_adapter_address,
    output logic        host_adapter_read,
    output logic        host_adapter_write,
    output logic [31:0] host_adapter_writedata,
    input  wire  [31:0] host_adapter_readdata,
    input  wire         host_adapter_waitrequest,
    input  wire         host_adapter_readdatavalid,
    // pc_mem: Avalon-MM memory initiator for short MEMRD32/MEMWR32 (one
    // access each, the host address as is). A read is answered DEFER and its
    // completion queued (MEM_DEFER_EN), or ACCEPT after WAIT_STATEs; a write
    // is answered ACCEPT once its write response arrives. An error response
    // gives NON_FATAL_ERROR (or an unsuccessful completion).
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

    // SignalTap debug port (docs/user: section Debug). dbg_bus is a fixed bit map
    // of the IP's state; dbg_trig pulses for one clock on its main error.
    output logic [63:0] dbg_bus,
    output logic        dbg_trig
);
    // ------------------------------------------------------------------
    // Ceil(log2()) function log2ceil of 4 = 2
    // ------------------------------------------------------------------
    function integer log2ceil;
        input reg [63:0] val;
        reg [63:0] i;
        begin
            i = 1;
            log2ceil = 0;
            while (i < val) begin
                log2ceil = log2ceil + 1;
                i = i << 1;
            end
        end
    endfunction

    localparam PC_RXFIFO_SIZE = 256;
    //(MAX_PC_PAYLOAD_SIZE_RANGE == 3'b001) ? 64 : 0;
    //     (MAX_PC_PAYLOAD_SIZE_RANGE == 3'b010) ? 128 : 
    //       (MAX_PC_PAYLOAD_SIZE_RANGE == 3'b011) ? 256 : 64;

    localparam PC_TXFIFO_SIZE = 256;
    //(MAX_PC_READREQ_SIZE_RANGE == 3'b001) ? 64 + 11 : 0;
    //     (MAX_PC_READREQ_SIZE_RANGE == 3'b010) ? 128 + 11 : 
    //       (MAX_PC_READREQ_SIZE_RANGE == 3'b011) ? 256 + 11 :
    //         (MAX_PC_READREQ_SIZE_RANGE == 3'b100) ? 512 + 11 :
    //           (MAX_PC_READREQ_SIZE_RANGE == 3'b101) ? 1024 + 11 :
    //             (MAX_PC_READREQ_SIZE_RANGE == 3'b110) ? 2048 + 11 :
    //               (MAX_PC_READREQ_SIZE_RANGE == 3'b111) ? 4096 + 11 : 64 + 11;

    localparam VW_FIFO_SIZE = 32;
    localparam VW_FIFO_WIDTHU = log2ceil(VW_FIFO_SIZE);
    localparam PC_RXFIFO_WIDTHU = log2ceil(PC_RXFIFO_SIZE);
    localparam PC_TXFIFO_WIDTHU = log2ceil(PC_TXFIFO_SIZE);
    localparam DATABYTE_ARR = 4;  //max is 4 byte for status data byte
    localparam HDRBYTE_ARR = 4;  //max is 4 byte because length byte is in byte1 and byte2
    localparam BYTE = 8;

    logic
        trigger_alert,
        start_det,
        espi_clk_int,
        update_crc,
        rx_update_crc,
        tx_update_crc,
        verify_crc,
        stop_det,
        crc_en,
        pop_vw_databyte,
        detect_getpc,
        detect_getnp,
        read_status_reg,
        read_error_reg;
    logic
        rx_detect_command,
        rx_detect_header,
        rx_detect_data,
        rx_detect_crc,
        detect_getvwire,
        detect_tx_idle,
        tx_with_cycletype,
        pc_channel_reset,
        rx_detect_data_end;
    logic pc_io_busy, pc_io_wait, pc_io_giveup, ws_last;
    logic
        tx_gen_waitstate,
        tx_gen_crc,
        tx_gen_command,
        tx_gen_header,
        tx_gen_cycletype,
        tx_gen_data,
        tx_gen_status,
        pec_mismatch,
        invalid_cmd,
        invalid_cycletype,
        vw_channel_en;
    logic
        rx_detect_header_end,
        rx_detect_command_end,
        invalid_putfifo,
        invalid_getfifo,
        detect_putpc,
        detect_putnp,
        detect_putvwire,
        detect_reset,
        interrupt;
    logic
        pc_free,
        np_free,
        pc_txfifo_avail,
        np_txfifo_avail,
        vwire_avail,
        malform_vw_packet,
        malform_pc_packet,
        error_condition1;
    logic
        error_condition2,
        rx_with_cycletype,
        alert_mode,
        pc_channel_en,
        opendrain_alert,
        detect_pc_cmd_withdata,
        invalid_ioport_addr,
        rx_detect_cycletype_end;
    logic
        detect_put_np_rxfifo,
        detect_put_pc_rxfifo,
        detect_get_np_txfifo,
        detect_get_pc_txfifo,
        detect_iord_short1b,
        detect_iord_short2b,
        detect_iord_short4b,
        spiclk_cnt_done_lh;
    logic
        detect_iord_short,
        detect_iowr_short,
        pc_channel_ready,
        ip_reset_n,
        vw_channel_ready,
        read_pc_rxfifo,
        read_np_rxfifo;
    logic
        detect_memrd_short,
        detect_pc_rsp_withdata,
        detect_rx_idle,
        rx_detect_crc_end,
        error_condition1_nxt2,
        invalid_cs_deassertion;
    logic
        espi_cs_n_nxt2,
        espi_cs_n_nxt4,
        trigger_output,
        spiclk_cnt_done_hl,
        trigger_output_high,
        read_status_regx2,
        read_error_regx2,
        read_pc_rxfifo_reg,
        read_np_rxfifo_reg,
        ws_counter_done;
    logic
        read_pc_rxfifo_regx2,
        read_np_rxfifo_regx2,
        tx_gen_length_h,
        tx_gen_length_l,
        pc_rxfifo_avail,
        np_rxfifo_avail,
        tx_gen_waitstate_reg,
        update_status_reg;
    logic
        write_error_reg,
        write_control_reg,
        get_pc_txfifo,
        get_np_txfifo,
        flush_crc,
        trigger_output_nxt2,
        detect_getstatus,
        detect_getconfig,
        detect_setconfig,
        resp_mod_en,
        bus_master_en,
        mem_accept_now,
        set_pc_tx_avail;
    logic [7:0]
        rx_crc_data_in,
        tx_crc_data_in,
        crc_data_in,
        crc_code_out,
        rxshift_data,
        resp_data[4],
        resp_status[2],
        tx_dataout_byte;
    logic [1:0] io_mode, avalon_status_reg;
    logic [3:0] resp_hdr_ptr, cmd_hdr_ptr;
    logic [7:0]
        command_byte,
        command_byte_duplic,
        command_byte_duplic2,
        command_byte_duplic3,
        crc_byte,
        resp_header,
        resp_crc,
        vw_data,
        vw_index,
        txfifo_rdata;
    logic [7:0]
        data_byte[DATABYTE_ARR],
        header_byte[HDRBYTE_ARR],
        resp_command,
        pc_rxfifo_rdata,
        np_rxfifo_rdata;
    logic [DWIDTH-1:0] espi_data_in, espi_data_out;
    logic [3:0] max_wait_state;
    logic [15:0] config_reg_addr, status_reg_dataout;
    logic [6:0] cmd_data_ptr, resp_data_ptr, length_byte;
    logic [11:0] length_full;
    logic [31:0] config_reg_datain, config_reg_dataout, pc_port_data;
    logic [2:0]
        freq_value,
        max_pc_payload_size,
        max_pc_readreq_size,
        cmd_data_array,
        rx_data_array_cnt,
        tx_data_array_cnt;
    logic [3:0] addr_ptr;
    logic [5:0] max_vw_count;
    logic [6:0] max_vw_count_int, vw_count;
    logic [1:0] rx_hdr_array_cnt, tx_status_cnt;
    logic [2:0] resp_data_array;
    logic [7:0] error_reg, vw_data_ptr;
    logic [4:0] resp_cycletype, cycletype_byte, cycletype_byte_duplic;
    logic [2:0] cmd_cycletype_msb, resp_cycletype_msb;
    logic [63:0] addr_byte;
    logic [6:0] payload_addr_boundary, max_payload_byte;
    logic [6:0] readreq_addr_boundary, max_readreq_byte;

    assign write_control_reg = (avmm_write && avmm_address == 5'h04);
    // Reset-warning auto-acknowledge (avmm 0x1C, as the AST2600's ESPI080
    // [2:0]): bit 0 SUS_WARN#, bit 1 OOB_RST_WARN, bit 2 HOST_RST_WARN. While
    // a bit is set the matching ACK wire follows its WARN wire and the input
    // pin is ignored, so a warm reset is acknowledged even with the BMC's
    // firmware hung (a missed HOST_RST_ACK turns the warm reset global, BHS
    // debug handbook 726890 2.4.1). All three are set at reset. Only the
    // BMC-side reset_n clears them: eSPI Reset# and PLTRST# keep them.
    logic [2:0] auto_ack;
    logic read_auto_ack_reg, read_auto_ack_regx2;
    always_ff @(posedge clk) begin
        if (!reset_n) begin
            auto_ack <= 3'b111;
            read_auto_ack_reg <= 1'b0;
            read_auto_ack_regx2 <= 1'b0;
        end else begin
            if (avmm_write && avmm_address == 5'h1C) auto_ack <= avmm_writedata[2:0];
            read_auto_ack_reg <= avmm_read && avmm_address == 5'h1C;
            read_auto_ack_regx2 <= read_auto_ack_reg;
        end
    end
    wire sus_ack_n_eff = auto_ack[0] ? sus_warn_n : sus_ack_n;
    wire oob_rst_ack_eff = auto_ack[1] ? oob_rst_warn : oob_rst_ack;
    wire host_rst_ack_eff = auto_ack[2] ? host_rst_warn : host_rst_ack;
    assign write_error_reg = (avmm_write && avmm_address == 5'h18);
    assign avmm_readdata     = (read_status_regx2) ? {{30{1'b0}}, avalon_status_reg} :		// read data latency = 2
        (read_error_regx2) ? {{24{1'b0}}, error_reg} : 
                               (read_pc_rxfifo_regx2) ? {{24{1'b0}}, pc_rxfifo_rdata} : 
                                 (read_np_rxfifo_regx2) ? {{24{1'b0}}, np_rxfifo_rdata} :
        (read_auto_ack_regx2) ? {29'h0, auto_ack} : {32{1'b0}};
    assign trigger_alert = espi_cs_n && espi_cs_n_nxt4 && update_status_reg;		// to meet tSHAA by ANDing with espi_cs_n_nxt4, ANDing with espi_cs_n so that Alert wont happen after espi_cs_n is low
    // eSPI Reset# is a pin, asynchronous to clk. This synchronizer asserts its
    // output at once and releases it on clk, so every clk-domain flop can reset
    // synchronously from it. The pins and the espi_clk domain use the raw pin.
    logic [1:0] espi_reset_sync;
    always_ff @(posedge clk or negedge espi_reset_n) begin  // async-reset: reset synchronizer
        if (!espi_reset_n) espi_reset_sync <= 2'b00;
        else espi_reset_sync <= {espi_reset_sync[0], 1'b1};
    end
    wire espi_reset_clk_n = espi_reset_sync[1];

    assign ip_reset_n = espi_reset_clk_n && reset_n;
    //assign espi_data = ~espi_reset_n ? {DWIDTH{1'bZ}} :      // tristate the pins when eSPI Reset# is asserted
    //                     (trigger_output || (trigger_output_high) || (trigger_alert && alert_mode == 1'b0)) ? espi_data_out : {DWIDTH{1'bZ}};
    assign espi_data_o = espi_data_out;
    assign espi_data_in = espi_data_i;
    // ALERT# is released in eSPI reset and, when open-drain, whenever it is not
    // pulling low.
    assign espi_alert_n_o = ~trigger_alert;
    assign espi_alert_n_oe = espi_reset_n && (trigger_alert || !opendrain_alert);
    // The data pins release the moment eSPI Reset# asserts, not at the next
    // clk edge: the flops behind trigger_alert (an in-band alert drives IO1)
    // reset synchronously, so the raw pin gates every output enable.
    logic [DWIDTH-1:0] data_oe_int;
    assign espi_data_oe = espi_reset_n ? data_oe_int : '0;
    assign max_vw_count_int = max_vw_count + 6'h1;  //max_vw_count + 1 because its 0-base value
    assign malform_vw_packet = (vw_data_ptr > max_vw_count);  // max_vw_count_int);
    // PUT_PC/PUT_NP without FREE (841685 Table 24): FREE as GET_STATUS
    // advertises it, so also while PLTRST# is low or the channel is
    // disabled, not only while the FIFO is full (Phase 4 resets). The VW
    // channel is always free.
    wire pc_free_adv = pc_free && pltrst_n && pc_channel_en;
    wire np_free_adv = np_free && pltrst_n && pc_channel_en;
    assign invalid_putfifo = ((~pc_free_adv && rx_detect_command_end && detect_put_pc_rxfifo) ||
                              (~np_free_adv && rx_detect_command_end && detect_put_np_rxfifo));
    assign invalid_getfifo = ((~pc_txfifo_avail && rx_detect_command_end && detect_getpc) || (~np_txfifo_avail && rx_detect_command_end && detect_getnp) || (~vwire_avail && rx_detect_command_end && detect_getvwire));
    assign rx_crc_data_in = (rx_detect_command && spiclk_cnt_done_hl) ? command_byte_duplic :
                          (rx_detect_header && spiclk_cnt_done_hl) ? header_byte[rx_hdr_array_cnt] :
                            (rx_detect_data && spiclk_cnt_done_hl) ? data_byte[rx_data_array_cnt] :
                              (rx_detect_crc && spiclk_cnt_done_hl) ? crc_byte : {8{1'b0}};

    assign tx_crc_data_in = (tx_gen_command && spiclk_cnt_done_lh) ? resp_command :     
                          (tx_gen_cycletype && spiclk_cnt_done_lh) ? {3'h0, resp_cycletype} :
                            (tx_gen_header && spiclk_cnt_done_lh) ? resp_header : 
                              (tx_gen_data && spiclk_cnt_done_lh) ? resp_data[tx_data_array_cnt] : 
                                (tx_gen_status && spiclk_cnt_done_lh) ? resp_status[tx_status_cnt] : {8{1'b0}};

    assign crc_data_in = (rx_update_crc) ? rx_crc_data_in :
                       (tx_update_crc) ? tx_crc_data_in : {8{1'b0}};

    assign rx_update_crc  = (rx_detect_command || rx_detect_header || rx_detect_data || rx_detect_crc);
    assign tx_update_crc  = (tx_gen_command || tx_gen_header || tx_gen_cycletype || tx_gen_data || tx_gen_status);

    assign update_crc = ((rx_update_crc && spiclk_cnt_done_hl) || (tx_update_crc && spiclk_cnt_done_lh));
    assign irq = interrupt;
    assign read_pc_rxfifo = (avmm_read && avmm_address == 5'h08);
    assign read_np_rxfifo = (avmm_read && avmm_address == 5'h10);

    always_ff @(posedge clk) begin
        if (!ip_reset_n) flush_crc <= 1'b0;
        else if (stop_det || (~tx_gen_waitstate && tx_gen_waitstate_reg)) flush_crc <= 1'b1;
        else flush_crc <= 1'b0;
    end

    always_ff @(posedge clk) begin
        if (!ip_reset_n) begin
            max_payload_byte <= {7{1'b0}};
            max_readreq_byte <= {7{1'b0}};
        end else begin
            if (max_pc_payload_size == 3'b001) max_payload_byte <= 7'd64;

            if (max_pc_readreq_size == 3'b001) max_readreq_byte <= 7'd64;
        end
    end

    always_ff @(posedge clk) begin
        if (!ip_reset_n) begin
            payload_addr_boundary <= 7'h0;
            readreq_addr_boundary <= 7'h0;
        end else begin
            payload_addr_boundary <= max_payload_byte - 7'h1;
            readreq_addr_boundary <= max_readreq_byte - 7'h1;
        end
    end

    // The packet's whole length field (841685 Table 6: 12 bits, 0 is 4096),
    // not length_byte's low 7 bits: a 128-byte read request read as 0 and
    // was not malformed (Phase 4, err_malformed). Taken by the rx shifter
    // when the length arrives (length_full): header_byte is a ring, and a
    // memory packet's address bytes overwrite the length slots (#41 review).
    wire [11:0] pc_len12 = length_full;
    wire [12:0] pc_len = (pc_len12 == 12'h0) ? 13'd4096 : {1'b0, pc_len12};
    always_ff @(posedge clk) begin
        if (!ip_reset_n) begin
            malform_pc_packet <= 1'b0;
        end else begin
            if (detect_pc_cmd_withdata && rx_detect_header_end && ((13'(addr_byte[6:0] & payload_addr_boundary) + pc_len) > 13'(max_payload_byte)))  // for memory wite and completion with data
                malform_pc_packet <= 1'b1;
            else if (detect_putnp && rx_detect_header_end && ((13'(addr_byte[6:0] & readreq_addr_boundary) + pc_len) > 13'(max_readreq_byte)))  // for memory read
                malform_pc_packet <= 1'b1;
            else malform_pc_packet <= 1'b0;
        end
    end

    always_ff @(posedge clk) begin
        if (!ip_reset_n) begin
            error_condition1 <= 1'b0;  // condition to issue no-RESPONSE
        end else if (stop_det) begin
            error_condition1 <= 1'b0;
        end else if (invalid_cmd || invalid_cycletype || pec_mismatch) begin
            error_condition1 <= 1'b1;
        end
    end

    always_ff @(posedge clk) begin
        if (!ip_reset_n) begin
            error_condition2 <= 1'b0;  // condition to issue fatal error response
        end else if (stop_det) begin
            error_condition2 <= 1'b0;
        end
    else if (invalid_putfifo || invalid_getfifo || malform_vw_packet || malform_pc_packet) begin
            error_condition2 <= 1'b1;
        end
    end

    always_ff @(posedge clk) begin
        if (!ip_reset_n) begin
            verify_crc <= 1'b0;
        end else begin
            if (rx_detect_crc && update_crc && crc_en) verify_crc <= 1'b1;
            else verify_crc <= 1'b0;
        end
    end

    always_ff @(posedge clk) begin
        if (!ip_reset_n) begin
            tx_gen_waitstate_reg <= 1'b0;
            read_status_reg <= 1'b0;
            read_status_regx2 <= 1'b0;
            read_error_reg <= 1'b0;
            read_error_regx2 <= 1'b0;
            read_pc_rxfifo_reg <= 1'b0;
            read_np_rxfifo_reg <= 1'b0;
        end else begin
            tx_gen_waitstate_reg <= tx_gen_waitstate;
            read_status_regx2 <= read_status_reg;
            read_error_regx2 <= read_error_reg;
            read_pc_rxfifo_reg <= read_pc_rxfifo;
            read_np_rxfifo_reg <= read_np_rxfifo;
            read_pc_rxfifo_regx2 <= read_pc_rxfifo_reg;
            read_np_rxfifo_regx2 <= read_np_rxfifo_reg;

            if (avmm_read && avmm_address == 5'h0) read_status_reg <= 1'b1;
            else read_status_reg <= 1'b0;

            if (avmm_read && avmm_address == 5'h18) read_error_reg <= 1'b1;
            else read_error_reg <= 1'b0;
        end
    end

    generate
        if (CHANNEL_SUPPORT == 8'b00000001 || CHANNEL_SUPPORT == 8'b00000011) begin: pc_channel_enable_blk

            logic pc_error_condition, flush_pc_fifo, write_np_txfifo, write_pc_txfifo;
            logic [7:0] txfifo_wdata;
            assign txfifo_wdata = avmm_writedata[7:0];
            assign write_np_txfifo = (avmm_write && avmm_address == 5'h14);
            assign write_pc_txfifo = (avmm_write && avmm_address == 5'h0C);

            always_ff @(posedge clk) begin
                if (!ip_reset_n) begin
                    pc_error_condition <= 1'b0;  // condition to drop pc command
                end else if (stop_det) begin
                    pc_error_condition <= 1'b0;
                end
    else if (invalid_cmd || invalid_cycletype || pec_mismatch || invalid_putfifo || invalid_getfifo || malform_pc_packet) begin
                    pc_error_condition <= 1'b1;
                end
            end

            always_ff @(posedge clk) begin
                if (!ip_reset_n) flush_pc_fifo <= 1'b0;
                else if (stop_det) begin
                    flush_pc_fifo <= 1'b0;
                end
    else if (invalid_cmd || invalid_cycletype || pec_mismatch || invalid_putfifo || invalid_getfifo || malform_pc_packet) begin
                    flush_pc_fifo <= 1'b1;
                end
            end

            espi_pc_channel #(
                .HDRBYTE_ARR     (HDRBYTE_ARR),
                .DATABYTE_ARR    (DATABYTE_ARR),
                .PC_RXFIFO_SIZE  (PC_RXFIFO_SIZE),
                .PC_RXFIFO_WIDTHU(PC_RXFIFO_WIDTHU),
                .PC_TXFIFO_SIZE  (PC_TXFIFO_SIZE),
                .PC_TXFIFO_WIDTHU(PC_TXFIFO_WIDTHU),
                .DEVICE_FAMILY   (DEVICE_FAMILY),
                .MEM_DEFER_EN    (MEM_DEFER_EN)
            ) espi_pc_channel_inst (
                .clk                      (clk),
                .reset_n                  (reset_n),
                .pltrst_n                 (pltrst_n),
                .pc_channel_reset         (pc_channel_reset),
                .pc_error_condition       (pc_error_condition),
                .pec_mismatch             (pec_mismatch),
                .flush_pc_fifo            (flush_pc_fifo),
                .stop_det                 (stop_det),
                .pc_channel_en            (pc_channel_en),
                .read_pc_rxfifo           (read_pc_rxfifo),
                .read_np_rxfifo           (read_np_rxfifo),
                .txfifo_wdata             (txfifo_wdata),
                .rx_hdr_array_cnt         (rx_hdr_array_cnt),
                .rx_data_array_cnt        (rx_data_array_cnt),
                .data_byte                (data_byte),
                .header_byte              (header_byte),
                .command_byte             (command_byte),
                .rx_detect_header         (rx_detect_header),
                .rx_detect_header_end     (rx_detect_header_end),
                .rx_detect_data           (rx_detect_data),
                .rx_detect_data_end       (rx_detect_data_end),
                .rx_detect_crc_end        (rx_detect_crc_end),
                .rx_detect_command        (rx_detect_command),
                .tx_gen_command           (tx_gen_command),
                .tx_gen_header            (tx_gen_header),
                .tx_gen_data              (tx_gen_data),
                .spiclk_cnt_done_lh       (spiclk_cnt_done_lh),
                .spiclk_cnt_done_hl       (spiclk_cnt_done_hl),
                .detect_put_np_rxfifo     (detect_put_np_rxfifo),
                .detect_put_pc_rxfifo     (detect_put_pc_rxfifo),
                .detect_get_np_txfifo     (detect_get_np_txfifo),
                .detect_get_pc_txfifo     (detect_get_pc_txfifo),
                .detect_iord_short        (detect_iord_short),
                .detect_iowr_short        (detect_iowr_short),
                .write_pc_txfifo          (write_pc_txfifo),
                .write_np_txfifo          (write_np_txfifo),
                .pc_free                  (pc_free),
                .np_free                  (np_free),
                .pc_rxfifo_avail          (pc_rxfifo_avail),
                .np_rxfifo_avail          (np_rxfifo_avail),
                .pc_channel_ready         (pc_channel_ready),
                .pc_rxfifo_rdata          (pc_rxfifo_rdata),
                .np_rxfifo_rdata          (np_rxfifo_rdata),
                .txfifo_rdata             (txfifo_rdata),
                .invalid_ioport_addr      (invalid_ioport_addr),
                .get_pc_txfifo            (get_pc_txfifo),
                .mem_accept_now           (mem_accept_now),
                .set_pc_tx_avail          (set_pc_tx_avail),
                .pc_io_read               (host_adapter_read),
                .pc_io_write              (host_adapter_write),
                .pc_io_wdata              (host_adapter_writedata),
                .pc_io_rdata              (host_adapter_readdata[7:0]),
                .pc_io_waitrequest        (host_adapter_waitrequest),
                .pc_io_readdatavalid      (host_adapter_readdatavalid),
                .pc_io_busy               (pc_io_busy),
                .pc_io_wait               (pc_io_wait),
                .pc_io_giveup             (pc_io_giveup),
                .pc_io_address            (host_adapter_address),
                .pc_mem_address           (pc_mem_address),
                .pc_mem_read              (pc_mem_read),
                .pc_mem_write             (pc_mem_write),
                .pc_mem_writedata         (pc_mem_writedata),
                .pc_mem_byteenable        (pc_mem_byteenable),
                .pc_mem_readdata          (pc_mem_readdata),
                .pc_mem_waitrequest       (pc_mem_waitrequest),
                .pc_mem_readdatavalid     (pc_mem_readdatavalid),
                .pc_mem_response          (pc_mem_response),
                .pc_mem_writeresponsevalid(pc_mem_writeresponsevalid),
                .get_np_txfifo            (get_np_txfifo),
                .pc_port_data             (pc_port_data)
            );

        end else begin : pc_channel_disable_blk
            assign pc_io_busy = 0;
            assign pc_io_wait = 0;
            assign pc_free = 0;
            assign np_free = 0;
            assign pc_rxfifo_avail = 0;
            assign np_rxfifo_avail = 0;
            assign get_pc_txfifo = 0;
            assign mem_accept_now = 0;
            assign set_pc_tx_avail = 0;
            assign get_np_txfifo = 0;
            assign pc_channel_ready = 0;
            assign pc_rxfifo_rdata = {8{1'b0}};
            assign np_rxfifo_rdata = {8{1'b0}};
            assign txfifo_rdata = {8{1'b0}};
            assign invalid_ioport_addr = 0;
            assign pc_port_data = {32{1'b0}};
            assign host_adapter_address = 16'h0;
            assign host_adapter_read = 1'b0;
            assign host_adapter_write = 1'b0;
            assign host_adapter_writedata = 32'h0;
            assign pc_mem_address = 32'h0;
            assign pc_mem_read = 1'b0;
            assign pc_mem_write = 1'b0;
            assign pc_mem_writedata = 32'h0;
            assign pc_mem_byteenable = 4'h0;
        end
    endgenerate

    espi_condt_det #(
        .DWIDTH(DWIDTH)
    ) espi_condt_det_inst (
        .clk                   (clk),
        .reset_n               (reset_n),
        .espi_cs_n             (espi_cs_n),
        .espi_clk              (espi_clk),
        .espi_reset_n          (espi_reset_n),
        .espi_data_in          (espi_data_in),
        .rx_detect_command     (rx_detect_command),
        .rx_detect_crc         (rx_detect_crc),
        .detect_rx_idle        (detect_rx_idle),
        .tx_gen_crc            (tx_gen_crc),
        .detect_tx_idle        (detect_tx_idle),
        .trigger_alert         (trigger_alert),
        .alert_mode            (alert_mode),
        .io_mode               (io_mode),
        .tx_dataout_byte       (tx_dataout_byte),
        .max_wait_state        (max_wait_state),
        .error_condition1      (error_condition1),
        .tx_gen_waitstate      (tx_gen_waitstate),
        .rxshift_data_nxt2     (rxshift_data),
        .trigger_output        (trigger_output),
        .trigger_output_high   (trigger_output_high),
        .start_det             (start_det),
        .stop_det              (stop_det),
        .espi_data_out         (espi_data_out),
        .espi_data_oe          (data_oe_int),
        .espi_cs_n_nxt2        (espi_cs_n_nxt2),
        .espi_cs_n_nxt4        (espi_cs_n_nxt4),
        .spiclk_cnt_done_lh    (spiclk_cnt_done_lh),
        .spiclk_cnt_done_hl    (spiclk_cnt_done_hl),
        .invalid_cs_deassertion(invalid_cs_deassertion),
        .error_condition1_nxt2 (error_condition1_nxt2),
        .ws_counter_done       (ws_counter_done),
        .ws_last               (ws_last)
    );

    espi_tx_shifter #(
        .DWIDTH(DWIDTH)
    ) espi_tx_shifter_inst (
        .clk                 (clk),
        .ip_reset_n          (ip_reset_n),
        .rx_detect_crc       (rx_detect_crc),
        .tx_with_cycletype   (tx_with_cycletype),
        .detect_put_np_rxfifo(detect_put_np_rxfifo && !mem_accept_now),
        .error_condition1    (error_condition1),
        .error_condition2    (error_condition2),
        .invalid_ioport_addr (invalid_ioport_addr),
        .stop_det            (stop_det),
        .start_det           (start_det),
        .resp_hdr_ptr        (resp_hdr_ptr),
        .resp_data_ptr       (resp_data_ptr),
        .resp_data_array     (resp_data_array),
        .io_mode             (io_mode),
        .spiclk_cnt_done_hl  (spiclk_cnt_done_hl),
        .ws_counter_done     (ws_counter_done),
        .ws_last             (ws_last),
        .pc_io_busy          (pc_io_wait),
        .pc_io_error         (invalid_ioport_addr),
        .pc_io_giveup        (pc_io_giveup),
        .resp_header         (resp_header),
        .resp_cycletype      (resp_cycletype),
        .resp_cycletype_msb  (resp_cycletype_msb),
        .resp_data           (resp_data),
        .resp_status         (resp_status),
        .resp_crc            (crc_code_out),
        .tx_status_cnt       (tx_status_cnt),
        .tx_data_array_cnt   (tx_data_array_cnt),
        .tx_gen_waitstate    (tx_gen_waitstate),
        .tx_gen_command      (tx_gen_command),
        .tx_gen_header       (tx_gen_header),
        .tx_gen_cycletype    (tx_gen_cycletype),
        .tx_gen_length_h     (tx_gen_length_h),
        .tx_gen_length_l     (tx_gen_length_l),
        .tx_gen_data         (tx_gen_data),
        .tx_gen_status       (tx_gen_status),
        .tx_gen_crc          (tx_gen_crc),
        .tx_dataout_byte     (tx_dataout_byte),
        .resp_command        (resp_command),
        .detect_tx_idle      (detect_tx_idle)
    );


    espi_resp_gen espi_resp_gen_inst (
        .clk                   (clk),
        .reset_n               (reset_n),
        .stop_det              (stop_det),
        .status_reg_dataout    (status_reg_dataout),
        .tx_gen_status         (tx_gen_status),
        .tx_gen_command        (tx_gen_command),
        .tx_gen_data           (tx_gen_data),
        .tx_gen_header         (tx_gen_header),
        .tx_gen_cycletype      (tx_gen_cycletype),
        .tx_gen_length_h       (tx_gen_length_h),
        .tx_gen_length_l       (tx_gen_length_l),
        .spiclk_cnt_done_hl    (spiclk_cnt_done_hl),
        .spiclk_cnt_done_lh    (spiclk_cnt_done_lh),
        .tx_data_array_cnt     (tx_data_array_cnt),
        .config_reg_dataout    (config_reg_dataout),
        .pc_port_data          (pc_port_data),
        .txfifo_rdata          (txfifo_rdata),
        .detect_getvwire       (detect_getvwire),
        .detect_getstatus      (detect_getstatus),
        .detect_getconfig      (detect_getconfig),
        .detect_setconfig      (detect_setconfig),
        .detect_iord_short     (detect_iord_short),
        .detect_iord_short1b   (detect_iord_short1b),
        .detect_iord_short2b   (detect_iord_short2b),
        .detect_iord_short4b   (detect_iord_short4b),
        // A short memory read answered at once carries its data (MEM_DEFER_EN 0);
        // a deferred one has none.
        .detect_memrd_short    (detect_memrd_short && !MEM_DEFER_EN),
        .memrd_len             (command_byte[1] ? 3'd4 : command_byte[0] ? 3'd2 : 3'd1),
        .detect_getpc          (detect_getpc),
        .detect_getnp          (detect_getnp),
        .resp_data             (resp_data),
        .resp_status           (resp_status),
        .resp_header           (resp_header),
        .resp_cycletype        (resp_cycletype),
        .resp_cycletype_msb    (resp_cycletype_msb),
        .vw_data               ({vw_data, vw_index}),
        .vw_count              (vw_count),
        .vwire_avail           (vwire_avail),
        .resp_hdr_ptr          (resp_hdr_ptr),
        .resp_data_ptr         (resp_data_ptr),
        .resp_data_array       (resp_data_array),
        .pop_vw_databyte       (pop_vw_databyte),
        .detect_pc_rsp_withdata(detect_pc_rsp_withdata),
        .tx_with_cycletype     (tx_with_cycletype)
    );

    generate
        if (CHANNEL_SUPPORT == 8'b00000010 || CHANNEL_SUPPORT == 8'b00000011) begin: vw_channel_enable_blk

            logic malform_vw_packet_reg, pec_mismatch_reg;
            always_ff @(posedge clk) begin
                if (!ip_reset_n) begin
                    malform_vw_packet_reg <= 1'b0;  // condition to issue fatal error response
                    pec_mismatch_reg <= 1'b0;
                end else if (stop_det) begin
                    malform_vw_packet_reg <= 1'b0;
                    pec_mismatch_reg <= 1'b0;
                end else if (malform_vw_packet) begin
                    malform_vw_packet_reg <= 1'b1;
                end else if (pec_mismatch) begin
                    pec_mismatch_reg <= 1'b1;
                end
            end

            espi_vw_channel #(
                .VW_FIFO_SIZE  (VW_FIFO_SIZE),
                .VW_FIFO_WIDTHU(VW_FIFO_WIDTHU),
                .DATABYTE_ARR  (DATABYTE_ARR),
                .DEVICE_FAMILY (DEVICE_FAMILY)
            ) espi_vw_channel_inst (
                .clk                   (clk),
                .reset_n               (reset_n),
                .espi_reset_n          (espi_reset_clk_n),
                .rx_data_array_cnt     (rx_data_array_cnt),
                .vw_channel_en         (vw_channel_en),
                .malform_vw_packet_reg (malform_vw_packet_reg),
                .pec_mismatch_reg      (pec_mismatch_reg),
                .rsmrst_n              (rsmrst_n),
                .data_byte             (data_byte),
                .stop_det              (stop_det),
                .rx_detect_crc_end     (rx_detect_crc_end),
                .detect_putvwire       (detect_putvwire),
                .spiclk_cnt_done_hl    (spiclk_cnt_done_hl),
                .irq_evt_valid         (irq_evt_valid),
                .irq_evt_index         (irq_evt_index),
                .irq_evt_data          (irq_evt_data),
                .irq_evt_ready         (irq_evt_ready),
                .irq_evt_hold          (irq_evt_hold),
                .irq_evt_resync        (irq_evt_resync),
                .irq_evt_lost          (irq_evt_lost),
                .vw_out_valid          (vw_out_valid),
                .vw_out_index          (vw_out_index),
                .vw_out_data           (vw_out_data),
                .vw_out_ready          (vw_out_ready),
                .vw_out_reset          (vw_out_reset),
                .vw_out_resync         (vw_out_resync),
                .vw_in_valid           (vw_in_valid),
                .vw_in_index           (vw_in_index),
                .vw_in_data            (vw_in_data),
                .slave_boot_load_done  (slave_boot_load_done),
                .slave_boot_load_status(slave_boot_load_status),
                .error_fatal           (error_fatal),
                .error_nonfatal        (error_nonfatal),
                .sus_ack_n             (sus_ack_n_eff),
                .oob_rst_ack           (oob_rst_ack_eff),
                .wake_n                (wake_n),
                .pme_n                 (pme_n),
                .sci_n                 (sci_n),
                .smi_n                 (smi_n),
                .rcin_n                (rcin_n),
                .host_rst_ack          (host_rst_ack_eff),
                .ec_to_pch             (ec_to_pch),
                .pop_vw_databyte       (pop_vw_databyte),
                .tx_gen_crc            (tx_gen_crc),
                .spiclk_cnt_done_lh    (spiclk_cnt_done_lh),
                .max_vw_count_int      (max_vw_count_int),
                .vw_channel_ready      (vw_channel_ready),
                .vwire_avail           (vwire_avail),
                .vw_data               (vw_data),
                .vw_index              (vw_index),
                .vw_count              (vw_count),
                .slp_s3_n              (slp_s3_n),
                .slp_s4_n              (slp_s4_n),
                .slp_s5_n              (slp_s5_n),
                .sus_warn_n            (sus_warn_n),
                .sus_stat_n            (sus_stat_n),
                .oob_rst_warn          (oob_rst_warn),
                .host_rst_warn         (host_rst_warn),
                .smiout_n              (smiout_n),
                .nmiout_n              (nmiout_n),
                .host_c10              (host_c10),
                .pltrst_n              (pltrst_n),
                .sus_pwrdn_ack         (sus_pwrdn_ack),
                .slp_a_n               (slp_a_n),
                .slp_lan_n             (slp_lan_n),
                .slp_wlan_n            (slp_wlan_n),
                .pch_to_ec             (pch_to_ec)
            );
        end else begin : vw_channel_disable_blk
            assign vw_channel_ready = 0;
            assign vwire_avail = 0;
            assign vw_data = 8'h0;
            assign vw_index = 8'h0;
            assign vw_count = 7'h0;
            assign pltrst_n = 1'b1;
            assign vw_out_ready = 1'b0;
            assign vw_out_reset = 1'b1;
            assign vw_out_resync = 1'b0;
            assign irq_evt_ready = 1'b0;
            assign irq_evt_hold = 1'b1;
            assign irq_evt_resync = 1'b0;
            assign irq_evt_lost = 9'h0;
            assign vw_in_valid = 1'b0;
            assign vw_in_index = 8'h0;
            assign vw_in_data = 8'h0;
        end
    endgenerate

    espi_cmd_det #(
        .DATABYTE_ARR(DATABYTE_ARR),
        .HDRBYTE_ARR (HDRBYTE_ARR)
    ) espi_cmd_det_inst (
        .clk                    (clk),
        .reset_n                (reset_n),
        .stop_det               (stop_det),
        .rx_detect_command_end  (rx_detect_command_end),
        .rx_detect_cycletype_end(rx_detect_cycletype_end),
        .rx_detect_header       (rx_detect_header),
        .command_byte           (command_byte),
        .command_byte_duplic    (command_byte_duplic),
        .command_byte_duplic2   (command_byte_duplic2),
        .command_byte_duplic3   (command_byte_duplic3),
        .data_byte              (data_byte),
        .header_byte            (header_byte),
        .length_byte            (length_byte),
        .crc_byte               (crc_byte),
        .cycletype_byte         (cycletype_byte),
        .cycletype_byte_duplic  (cycletype_byte_duplic),
        .cmd_cycletype_msb      (cmd_cycletype_msb),
        .config_reg_addr        (config_reg_addr),
        .config_reg_datain      (config_reg_datain),
        .cmd_hdr_ptr            (cmd_hdr_ptr),
        .cmd_data_ptr           (cmd_data_ptr),
        .cmd_data_array         (cmd_data_array),
        .detect_getvwire        (detect_getvwire),
        .detect_getstatus       (detect_getstatus),
        .detect_getconfig       (detect_getconfig),
        .detect_setconfig       (detect_setconfig),
        .detect_putpc           (detect_putpc),
        .detect_putnp           (detect_putnp),
        .detect_getpc           (detect_getpc),
        .detect_getnp           (detect_getnp),
        .detect_putvwire        (detect_putvwire),
        .detect_put_np_rxfifo   (detect_put_np_rxfifo),
        .detect_put_pc_rxfifo   (detect_put_pc_rxfifo),
        .detect_get_np_txfifo   (detect_get_np_txfifo),
        .detect_get_pc_txfifo   (detect_get_pc_txfifo),
        .detect_pc_cmd_withdata (detect_pc_cmd_withdata),
        .detect_iord_short      (detect_iord_short),
        .detect_iowr_short      (detect_iowr_short),
        .detect_iord_short1b    (detect_iord_short1b),
        .detect_iord_short2b    (detect_iord_short2b),
        .detect_iord_short4b    (detect_iord_short4b),
        .detect_memrd_short     (detect_memrd_short),
        .detect_reset           (detect_reset),
        .invalid_cmd            (invalid_cmd),
        .invalid_cycletype      (invalid_cycletype),
        .rx_with_cycletype      (rx_with_cycletype),
        .vw_data_ptr            (vw_data_ptr),
        .addr_ptr               (addr_ptr)
    );

    espi_crc_gen espi_crc_gen_inst (
        .clk         (clk),
        .reset_n     (ip_reset_n),
        .crc_data_in (crc_data_in),
        .update_crc  (update_crc),
        .verify_crc  (verify_crc),
        .flush_crc   (flush_crc),
        .crc_code_out(crc_code_out),
        .pec_mismatch(pec_mismatch)
    );

    espi_rx_shifter #(
        .DWIDTH      (DWIDTH),
        .DATABYTE_ARR(DATABYTE_ARR),
        .HDRBYTE_ARR (HDRBYTE_ARR)
    ) espi_rx_shifter_inst (
        .clk                    (clk),
        .ip_reset_n             (ip_reset_n),
        .invalid_cmd            (invalid_cmd),
        .invalid_cycletype      (invalid_cycletype),
        .detect_reset           (detect_reset),
        .spiclk_cnt_done_lh     (spiclk_cnt_done_lh),
        .spiclk_cnt_done_hl     (spiclk_cnt_done_hl),
        .rxshift_data           (rxshift_data),
        .start_det              (start_det),
        .stop_det               (stop_det),
        .cmd_hdr_ptr            (cmd_hdr_ptr),
        .cmd_data_ptr           (cmd_data_ptr),
        .cmd_data_array         (cmd_data_array),
        .rx_with_cycletype      (rx_with_cycletype),
        .rx_hdr_array_cnt       (rx_hdr_array_cnt),
        .rx_data_array_cnt      (rx_data_array_cnt),
        .command_byte           (command_byte),
        .command_byte_duplic    (command_byte_duplic),
        .command_byte_duplic2   (command_byte_duplic2),
        .command_byte_duplic3   (command_byte_duplic3),
        .header_byte            (header_byte),
        .data_byte              (data_byte),
        .crc_byte               (crc_byte),
        .cycletype_byte         (cycletype_byte),
        .cycletype_byte_duplic  (cycletype_byte_duplic),
        .cmd_cycletype_msb      (cmd_cycletype_msb),
        .length_byte            (length_byte),
        .length_full            (length_full),
        .addr_byte              (addr_byte),
        .rx_detect_command      (rx_detect_command),
        .rx_detect_header       (rx_detect_header),
        .rx_detect_data         (rx_detect_data),
        .rx_detect_crc          (rx_detect_crc),
        .rx_detect_cycletype_end(rx_detect_cycletype_end),
        .rx_detect_command_end  (rx_detect_command_end),
        .rx_detect_header_end   (rx_detect_header_end),
        .rx_detect_data_end     (rx_detect_data_end),
        .rx_detect_crc_end      (rx_detect_crc_end),
        .detect_rx_idle         (detect_rx_idle)
    );

    espi_register #(
        .IO_MODE_RANGE            (IO_MODE_RANGE),
        .OPEN_DRAIN_ALERT_EN      (OPEN_DRAIN_ALERT_EN),
        .MAX_FREQ_RANGE           (MAX_FREQ_RANGE),
        .CHANNEL_SUPPORT          (CHANNEL_SUPPORT),
        .MAX_PC_PAYLOAD_SIZE_RANGE(MAX_PC_PAYLOAD_SIZE_RANGE),
        .MAX_VW_COUNT_SUPPORTED   (MAX_VW_COUNT_SUPPORTED)
    ) espi_register_inst (
        .clk                   (clk),
        .ip_reset_n            (ip_reset_n),
        .detect_reset          (detect_reset),
        .pltrst_n              (pltrst_n),
        .espi_cs_n_nxt2        (espi_cs_n_nxt2),
        .start_det             (start_det),
        .write_error_reg       (write_error_reg),
        .write_control_reg     (write_control_reg),
        .avmm_writedata        (avmm_writedata[7:0]),
        .invalid_cmd           (invalid_cmd),
        .invalid_cycletype     (invalid_cycletype),
        .crc_error             (pec_mismatch),
        .invalid_cs_deassertion(invalid_cs_deassertion),
        .invalid_putfifo       (invalid_putfifo),
        .invalid_getfifo       (invalid_getfifo),
        .malform_pc_packet     (malform_pc_packet),
        .malform_vw_packet     (malform_vw_packet),
        .stop_det              (stop_det),
        .tx_gen_status         (tx_gen_status),
        .detect_getstatus      (detect_getstatus),
        .detect_getconfig      (detect_getconfig),
        .detect_setconfig      (detect_setconfig),
        .vwire_avail           (vwire_avail),
        .pc_rxfifo_avail       (pc_rxfifo_avail),
        .np_rxfifo_avail       (np_rxfifo_avail),
        .np_free               (np_free),
        .pc_free               (pc_free),
        .get_pc_txfifo         (get_pc_txfifo),
        .get_np_txfifo         (get_np_txfifo),
        .set_pc_tx_avail       (set_pc_tx_avail),
        .pc_channel_ready      (pc_channel_ready),
        .vw_channel_ready      (vw_channel_ready),
        .config_reg_addr       (config_reg_addr),
        .config_reg_datain     (config_reg_datain),
        .max_wait_state        (max_wait_state),
        .io_mode               (io_mode),
        .config_reg_dataout    (config_reg_dataout),
        .status_reg_dataout    (status_reg_dataout),
        .crc_en                (crc_en),
        .resp_mod_en           (resp_mod_en),             // not supported
        .alert_mode            (alert_mode),
        .opendrain_alert       (opendrain_alert),
        .freq_value            (freq_value),
        .max_pc_readreq_size   (max_pc_readreq_size),
        .max_pc_payload_size   (max_pc_payload_size),
        .bus_master_en         (bus_master_en),           // not supported
        .pc_channel_en         (pc_channel_en),
        .max_vw_count          (max_vw_count),            // 0-base count
        .vw_channel_en         (vw_channel_en),
        .update_status_reg     (update_status_reg),
        .np_txfifo_avail       (np_txfifo_avail),
        .pc_txfifo_avail       (pc_txfifo_avail),
        .interrupt             (interrupt),
        .pc_channel_reset      (pc_channel_reset),
        .avalon_status_reg     (avalon_status_reg),
        .error_reg             (error_reg)
    );


    // ---------------------------------------------------------------------
    // SignalTap debug port. Synthesis removes it unless something taps it.
    // ---------------------------------------------------------------------
    logic [7:0] dbg_err_q;
    logic [1:0] dbg_ec_q;
    logic dbg_nf_q;
    assign dbg_bus = {
        3'h0,
        espi_data_oe,
        espi_data_o,
        espi_data_i,
        espi_reset_n,
        espi_clk,
        espi_cs_n,
        ip_reset_n,
        vw_channel_ready,
        pc_channel_ready,
        crc_en,
        io_mode,
        trigger_alert,
        np_rxfifo_avail,
        pc_rxfifo_avail,
        vwire_avail,
        np_txfifo_avail,
        pc_txfifo_avail,
        np_free,
        pc_free,
        pc_io_giveup,
        pc_io_busy,
        tx_gen_waitstate,
        pec_mismatch,
        invalid_cs_deassertion,
        invalid_cmd,
        error_condition2,
        error_condition1,
        error_reg,
        resp_command,
        command_byte
    };
    always_ff @(posedge clk) begin
        if (!reset_n) begin
            dbg_trig <= 1'b0;
            dbg_err_q <= '0;
            dbg_ec_q <= '0;
            dbg_nf_q <= '0;
        end else begin
            // A new Error register bit, a response suppressed (invalid command,
            // cycle type or CRC), a FATAL_ERROR condition, or a NON_FATAL_ERROR
            // from a client that missed the wait-state allowance.
            dbg_trig <= (|(error_reg & ~dbg_err_q)) || (error_condition1 && !dbg_ec_q[0]) ||
                (error_condition2 && !dbg_ec_q[1]) || (invalid_ioport_addr && !dbg_nf_q);
            dbg_err_q <= error_reg;
            dbg_ec_q <= {error_condition2, error_condition1};
            dbg_nf_q <= invalid_ioport_addr;
        end
    end

endmodule

`default_nettype wire
