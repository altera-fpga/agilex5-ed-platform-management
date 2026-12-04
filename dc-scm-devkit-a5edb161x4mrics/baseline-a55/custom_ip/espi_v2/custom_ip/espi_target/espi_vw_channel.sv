`timescale 1 ps / 1 ps
`default_nettype none

//----------------------
// NEED TO FIND OUT THE RESET PORT FOR vw CHANNEL
//
//----------------------------------------

`include "espi_header.iv"

module espi_vw_channel #(
    parameter VW_FIFO_SIZE   = 32,
    parameter VW_FIFO_WIDTHU = 6,
    parameter DATABYTE_ARR   = 4,
    parameter DEVICE_FAMILY  = "MAX 10 FPGA"
) (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        espi_reset_n,                          //
    input  wire  [2:0] rx_data_array_cnt,
    input  wire        malform_vw_packet_reg,
    input  wire        pec_mismatch_reg,
    input  wire        vw_channel_en,
    input  wire        rsmrst_n,
    input  wire  [7:0] data_byte             [DATABYTE_ARR],
    input  wire        stop_det,
    input  wire        rx_detect_crc_end,
    input  wire        detect_putvwire,
    input  wire        spiclk_cnt_done_hl,
    // IRQ events (irq_mapper): one Interrupt Event group (841685 Table 8)
    // at a time. index 0 carries IRQ 0-127, index 1 IRQ 128-255; data[7] is
    // the level (active high) and data[6:0] the IRQ line. ready pulses on the
    // clock the group is staged for GET_VWIRE (only when the VW FIFO has
    // room, so a staged group is always sent). hold is high while the host's
    // IRQ levels are reset and nothing is taken (eSPI Reset#, PLTRST#
    // asserted, or the VW channel disabled); resync pulses when a GET_VWIRE
    // that carried an IRQ group is cut before its CRC, and lost is that
    // group ({index, data}; the last one, if the frame carried several).
    input  wire        irq_evt_valid,
    input  wire        irq_evt_index,
    input  wire  [7:0] irq_evt_data,
    output logic       irq_evt_ready,
    output logic       irq_evt_hold,
    output logic       irq_evt_resync,
    output logic [8:0] irq_evt_lost,
    // Generic Target-to-Host groups (vw_gpio): a valid/ready request; ready
    // pulses on the clock the group is staged for GET_VWIRE (only when the VW
    // FIFO has room, so a staged group is always sent).
    input  wire        vw_out_valid,
    input  wire  [7:0] vw_out_index,
    input  wire  [7:0] vw_out_data,
    output logic       vw_out_ready,
    // High in eSPI Reset#: the host's copies of these groups are back at
    // their defaults.
    output logic       vw_out_reset,
    // One clock at the PLTRST# flush of the queue, or when a GET_VWIRE that
    // carried one of the client's groups is cut before its CRC: groups
    // already taken may have been lost, so the client sends its current
    // levels again.
    output logic       vw_out_resync,
    // Generic Host-to-Target groups: every PUT_VWIRE group whose index this
    // channel does not decode, one per clock, after the frame's CRC is good.
    output logic       vw_in_valid,
    output logic [7:0] vw_in_index,
    output logic [7:0] vw_in_data,
    input  wire        slave_boot_load_done,
    input  wire        slave_boot_load_status,
    // ERROR_FATAL and ERROR_NONFATAL (index 5, bits 1 and 2): the Target
    // reports a fatal or non-fatal error to the host (841685 Table 25).
    input  wire        error_fatal,
    input  wire        error_nonfatal,
    input  wire        sus_ack_n,
    input  wire        oob_rst_ack,                           //
    input  wire        wake_n,
    input  wire        pme_n,
    input  wire        sci_n,
    input  wire        smi_n,
    input  wire        rcin_n,
    input  wire        host_rst_ack,                          //
    input  wire  [7:0] ec_to_pch,
    input  wire        pop_vw_databyte,
    // The response is in its CRC byte (tx_gen_crc), and the rising-edge
    // byte boundary: together they tell when the host has sampled the
    // GET_VWIRE response's last CRC bit.
    input  wire        tx_gen_crc,
    input  wire        spiclk_cnt_done_lh,
    input  wire  [6:0] max_vw_count_int,
    output logic       vw_channel_ready,
    output logic       vwire_avail,
    output logic [7:0] vw_data,
    output logic [7:0] vw_index,
    output logic [6:0] vw_count,
    output logic       slp_s3_n,
    output logic       slp_s4_n,
    output logic       slp_s5_n,
    output logic       sus_warn_n,
    output logic       sus_stat_n,
    output logic       oob_rst_warn,                          //
    output logic       host_rst_warn,
    output logic       smiout_n,
    output logic       nmiout_n,
    output logic       host_c10,                              //
    output logic       pltrst_n,
    output logic       sus_pwrdn_ack,
    output logic       slp_a_n,
    output logic       slp_lan_n,
    output logic       slp_wlan_n,
    output logic [7:0] pch_to_ec
);

    logic put_fifo, pop_fifo, empty, full;
    logic [7:0] index, data, ec_to_pch_reg, vw_pch_to_ec;
    logic
        slave_boot_load_done_reg,
        slave_boot_load_status_reg,
        error_fatal_reg,
        error_nonfatal_reg,
        sus_ack_n_reg,
        oob_rst_ack_reg,
        wake_n_reg,
        pme_n_reg,
        sci_n_reg,
        smi_n_reg,
        rcin_n_reg,
        host_rst_ack_reg;
    logic
        vw_slp_s3_n,
        vw_slp_s4_n,
        vw_slp_s5_n,
        vw_sus_stat_n,
        vw_oob_rst_warn,
        vw_pltrst_n,
        vw_sus_warn_n,
        vw_host_rst_warn,
        vw_smiout_n,
        vw_nmiout_n;
    logic
        vw_sus_pwrdn_ack,
        vw_slp_a_n,
        vw_slp_lan_n,
        vw_slp_wlan_n,
        vw_index_rsm_reset_n,
        vw_index_espi_reset_n,
        vw_index_plt_reset_n,
        vw_host_c10;
    logic
        serve_index_5h,
        serve_index_81h,
        serve_index_4h,
        serve_index_6h,
        serve_index_40h,
        serve_index_45h,
        serve_index_46h;
    logic
        slave_boot_load_done_c,
        slave_boot_load_status_c,
        error_fatal_c,
        error_nonfatal_c,
        oob_rst_ack_c,
        wake_n_c,
        pme_n_c,
        sci_n_c,
        smi_n_c,
        rcin_n_c,
        host_rst_ack_c,
        sus_ack_n_c,
        ec_to_pch_low_c,
        ec_to_pch_high_c;
    logic serve_index_0h;  // an IRQ event group (index 0 or 1) is staged
    logic [VW_FIFO_WIDTHU-1:0] vw_count_num;

    // A group is staged (index, data and put_fifo set on one clock) only when
    // the FIFO can take it: not full, and no put already in flight. So a
    // staged group is never dropped, and a vw_out request that gets ready is
    // always sent. sel_* is the clock that stages each index (the same priority
    // as the select chains below); a change flag clears only then, so a change
    // that arrives while the index is being served is kept and sent next.
    wire stage_ok = !full && !put_fifo;
    // vw_out groups are taken only while the VW channel is enabled, from the
    // clock after it is: the Target's own wires queue their changes on that
    // clock, so they keep priority over vw_out (index 5 before 0x81, as the
    // Avenue City capture shows).
    logic ext_ready_q;
    always_ff @(posedge clk) begin
        if (!reset_n) ext_ready_q <= 1'b0;
        else ext_ready_q <= vw_channel_ready;
    end
    wire ext_valid = vw_out_valid && vw_channel_ready && ext_ready_q;
    wire any_5 = slave_boot_load_done_c || slave_boot_load_status_c || error_fatal_c ||
        error_nonfatal_c;
    wire any_4 = oob_rst_ack_c || wake_n_c || pme_n_c;
    wire any_6 = sci_n_c || smi_n_c || rcin_n_c || host_rst_ack_c;
    wire irq_go = irq_evt_valid && !irq_evt_hold;
    wire sel_0 = stage_ok && ~serve_index_0h && irq_go;
    wire sel_5 = stage_ok && !sel_0 && ~serve_index_5h && any_5;
    wire sel_81 = stage_ok && !(sel_0 || sel_5) && ~serve_index_81h && ext_valid;
    wire sel_4 = stage_ok && !(sel_0 || sel_5 || sel_81) && ~serve_index_4h && any_4;
    wire sel_6 = stage_ok && !(sel_0 || sel_5 || sel_81 || sel_4) && ~serve_index_6h && any_6;
    wire sel_40 = stage_ok && !(sel_0 || sel_5 || sel_81 || sel_4 || sel_6) &&
        ~serve_index_40h && sus_ack_n_c;
    wire sel_45 = stage_ok && !(sel_0 || sel_5 || sel_81 || sel_4 || sel_6 || sel_40) &&
        ~serve_index_45h && ec_to_pch_low_c;
    wire sel_46 = stage_ok &&
        !(sel_0 || sel_5 || sel_81 || sel_4 || sel_6 || sel_40 || sel_45) &&
        ~serve_index_46h && ec_to_pch_high_c;

    assign vw_channel_ready = vw_channel_en;

    // A PUT_VWIRE group has been received in this frame (vw_group_rx), and
    // the frame's CRC byte has (vw_crc_seen). CS# rising after a group but
    // before the CRC is an unexpected deassertion (841685 Table 24): the
    // frame is discarded like one with a bad CRC (vw_cut), for the Target's
    // own wires and for vw_in.
    wire vw_group_rx = detect_putvwire && spiclk_cnt_done_hl && (rx_data_array_cnt == 3'h1) &&
        ~malform_vw_packet_reg && vw_channel_ready;
    logic vw_open, vw_crc_seen;
    always_ff @(posedge clk) begin
        if (!vw_index_espi_reset_n || stop_det) begin
            vw_open <= 1'b0;
            vw_crc_seen <= 1'b0;
        end else begin
            if (vw_group_rx) vw_open <= 1'b1;
            if (detect_putvwire && rx_detect_crc_end) vw_crc_seen <= 1'b1;
        end
    end
    wire vw_cut = vw_open && !vw_crc_seen;
    assign vwire_avail = ~empty;
    assign pop_fifo = pop_vw_databyte;
    assign vw_index_rsm_reset_n = reset_n && rsmrst_n;
    assign vw_index_espi_reset_n = reset_n && espi_reset_n;
    assign vw_index_plt_reset_n = reset_n && pltrst_n;

    // PLTRST# falling starts a new host epoch: flush the target-to-controller queue
    // and its edge shadows once so the next channel enable re-announces them. A
    // level reset is wrong because the controller uses the channel while PLTRST# is low.
    logic pltrst_n_q, pltrst_epoch, vw_tx_reset_n;
    always_ff @(posedge clk) begin
        if (!vw_index_espi_reset_n) begin
            pltrst_n_q <= 1'b0;
            pltrst_epoch <= 1'b0;
        end else begin
            pltrst_n_q <= pltrst_n;
            pltrst_epoch <= pltrst_n_q && !pltrst_n;
        end
    end
    assign vw_tx_reset_n = vw_index_espi_reset_n && !pltrst_epoch;
    // The vw_out group is staged this clock; never on a reset or flush clock,
    // where the staging registers reset instead of queuing it.
    assign vw_out_ready = sel_81 && vw_tx_reset_n;
    assign irq_evt_ready = sel_0 && vw_tx_reset_n;
    // The host's IRQ levels are back at deasserted after eSPI Reset# and
    // while PLTRST# is asserted (the queue is flushed when it falls); IRQ
    // groups wait until the channel is enabled and PLTRST# is high.
    assign irq_evt_hold = !(vw_tx_reset_n && pltrst_n && vw_channel_ready);

    // What the host holds for the Target-to-Host wires outside the PLTRST#
    // reset (indexes 4, 5, 0x40, 0x45 and 0x46, reset by eSPI Reset#):
    // their reset values after eSPI Reset#, then each group's valid wires
    // once the GET_VWIRE that carries it has sent its CRC (hv_*). GET_VWIRE
    // pops a group during its response header (the FIFO is not show-ahead,
    // so the group is on its read data the clock after the pop); the pv_*
    // copies take it then, and become hv_* when the response completes. A
    // frame cut before that (#35) drops pv_* back to hv_* and re-arms what it
    // lost: each wire above whose input differs from the host's level, all
    // of index 6, or the current IRQ byte. The PLTRST#
    // flush can drop queued groups of these wires too, so after it each one
    // whose level differs from what the host holds is sent again. A missed
    // update only makes a redundant send.
    logic pop_q;
    logic pv_boot_done, pv_boot_status, pv_err_fatal, pv_err_nonfatal;
    logic pv_oob_rst_ack, pv_wake_n, pv_pme_n, pv_sus_ack_n;
    logic [7:0] pv_ec_to_pch;
    logic hv_boot_done, hv_boot_status, hv_err_fatal, hv_err_nonfatal;
    logic hv_oob_rst_ack, hv_wake_n, hv_pme_n, hv_sus_ack_n;
    logic [7:0] hv_ec_to_pch;
    // A GET_VWIRE has popped groups whose response is not complete, and
    // which of the untracked groups (an IRQ group, 6, or a vw_out client group) it
    // carried.
    logic pop_open, lost_irq, lost_6, lost_ext;
    // The response state runs a byte ahead of the pins: tx_gen_crc's byte
    // boundary is where the CRC byte starts going out, and the next rising-
    // edge boundary is the host's sample of its last bit.
    logic crc_out;
    wire vw_rsp_done = crc_out && spiclk_cnt_done_lh;
    always_ff @(posedge clk) begin
        if (!vw_index_espi_reset_n || stop_det || vw_rsp_done) crc_out <= 1'b0;
        else if (tx_gen_crc && spiclk_cnt_done_hl) crc_out <= 1'b1;
    end
    wire vw_commit = pop_open && vw_rsp_done;
    wire vw_abort = pop_open && stop_det && !vw_rsp_done;
    always_ff @(posedge clk) begin
        if (!vw_index_espi_reset_n) begin
            pop_q <= 1'b0;
            pop_open <= 1'b0;
            {lost_irq, lost_6, lost_ext} <= 3'h0;
            irq_evt_lost <= '0;
        end else begin
            pop_q <= pop_fifo;
            if (vw_commit || stop_det) begin
                pop_open <= 1'b0;
                {lost_irq, lost_6, lost_ext} <= 3'h0;
            end else begin
                if (pop_fifo) pop_open <= 1'b1;
                if (pop_q) begin
                    if (vw_index inside {`VW_INDEX_0H, `VW_INDEX_1H}) begin
                        lost_irq <= 1'b1;
                        irq_evt_lost <= {vw_index[0], vw_data};
                    end
                    if (vw_index == `VW_INDEX_6H) lost_6 <= 1'b1;
                    if (!(vw_index inside {`VW_INDEX_0H, `VW_INDEX_1H, `VW_INDEX_4H, `VW_INDEX_5H,
                        `VW_INDEX_6H, `VW_INDEX_40H, `VW_INDEX_45H, `VW_INDEX_46H}))
                        lost_ext <= 1'b1;
                end
            end
        end
    end
    always_ff @(posedge clk) begin
        if (!vw_index_espi_reset_n) begin
            pv_boot_done <= 1'b0;
            pv_boot_status <= 1'b0;
            pv_err_fatal <= 1'b0;
            pv_err_nonfatal <= 1'b0;
            pv_oob_rst_ack <= 1'b0;
            pv_wake_n <= 1'b1;
            pv_pme_n <= 1'b1;
            pv_sus_ack_n <= 1'b0;
            pv_ec_to_pch <= 8'h0;
        end else if (vw_abort) begin
            pv_boot_done <= hv_boot_done;
            pv_boot_status <= hv_boot_status;
            pv_err_fatal <= hv_err_fatal;
            pv_err_nonfatal <= hv_err_nonfatal;
            pv_oob_rst_ack <= hv_oob_rst_ack;
            pv_wake_n <= hv_wake_n;
            pv_pme_n <= hv_pme_n;
            pv_sus_ack_n <= hv_sus_ack_n;
            pv_ec_to_pch <= hv_ec_to_pch;
        end else if (pop_q) begin
            case (vw_index)
                `VW_INDEX_5H: begin
                    if (vw_data[4]) pv_boot_done <= vw_data[0];
                    if (vw_data[5]) pv_err_fatal <= vw_data[1];
                    if (vw_data[6]) pv_err_nonfatal <= vw_data[2];
                    if (vw_data[7]) pv_boot_status <= vw_data[3];
                end
                `VW_INDEX_4H: begin
                    if (vw_data[4]) pv_oob_rst_ack <= vw_data[0];
                    if (vw_data[6]) pv_wake_n <= vw_data[2];
                    if (vw_data[7]) pv_pme_n <= vw_data[3];
                end
                `VW_INDEX_40H: if (vw_data[4]) pv_sus_ack_n <= vw_data[0];
                `VW_INDEX_45H:
                for (int i = 0; i < 4; i++) if (vw_data[4+i]) pv_ec_to_pch[i] <= vw_data[i];
                `VW_INDEX_46H:
                for (int i = 0; i < 4; i++) if (vw_data[4+i]) pv_ec_to_pch[4+i] <= vw_data[i];
                default: ;
            endcase
        end
    end
    always_ff @(posedge clk) begin
        if (!vw_index_espi_reset_n) begin
            hv_boot_done <= 1'b0;
            hv_boot_status <= 1'b0;
            hv_err_fatal <= 1'b0;
            hv_err_nonfatal <= 1'b0;
            hv_oob_rst_ack <= 1'b0;
            hv_wake_n <= 1'b1;
            hv_pme_n <= 1'b1;
            hv_sus_ack_n <= 1'b0;
            hv_ec_to_pch <= 8'h0;
        end else if (vw_commit) begin
            hv_boot_done <= pv_boot_done;
            hv_boot_status <= pv_boot_status;
            hv_err_fatal <= pv_err_fatal;
            hv_err_nonfatal <= pv_err_nonfatal;
            hv_oob_rst_ack <= pv_oob_rst_ack;
            hv_wake_n <= pv_wake_n;
            hv_pme_n <= pv_pme_n;
            hv_sus_ack_n <= pv_sus_ack_n;
            hv_ec_to_pch <= pv_ec_to_pch;
        end
    end

    // vw_out: eSPI Reset# puts the host's copies of the client's groups back
    // at their defaults (vw_out_reset); the PLTRST# flush, or a GET_VWIRE
    // cut before its CRC, may drop groups the client has already handed
    // over, so it sends its current levels again (vw_out_resync).
    assign vw_out_reset = !vw_index_espi_reset_n;
    assign vw_out_resync = vw_index_espi_reset_n && (pltrst_epoch || (vw_abort && lost_ext));
    // A lost IRQ group: the client sends the levels the host may not hold.
    assign irq_evt_resync = vw_index_espi_reset_n && vw_abort && lost_irq;
    // scfifo's usedw reads 0 when the FIFO is full (it has log2(DEPTH) bits),
    // so a full FIFO counts as VW_FIFO_SIZE groups, not none.
    wire [6:0] vw_used = full ? 7'(VW_FIFO_SIZE) : {{(7 - VW_FIFO_WIDTHU) {1'b0}}, vw_count_num};
    wire [6:0] vw_count_level = (vw_used > max_vw_count_int) ? max_vw_count_int : vw_used;
    // One group per GET_VWIRE, as the Avenue City EC answers (link_vwire.txt:
    // every GET_VW has count 1). Lifting this cap returns FATAL_ERROR in the boot
    // replays; it is an open R5 review item, not a silent change.
    assign vw_count = (vw_count_level > 7'd1) ? 7'd1 : vw_count_level;

    // ----------------- MASTER TO SLAVE VW PORT -----------------------------------
    always_ff @(posedge clk) begin
        if (!vw_index_rsm_reset_n) begin
            slp_s3_n <= 1'b0;
            slp_s4_n <= 1'b0;
            slp_s5_n <= 1'b0;
            slp_lan_n <= 1'b0;
            slp_wlan_n <= 1'b0;
        end else begin
            if (stop_det && !vw_cut) begin
                slp_s3_n <= vw_slp_s3_n;
                slp_s4_n <= vw_slp_s4_n;
                slp_s5_n <= vw_slp_s5_n;
                slp_lan_n <= vw_slp_lan_n;
                slp_wlan_n <= vw_slp_wlan_n;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!vw_index_rsm_reset_n) begin
            vw_slp_s3_n <= 1'b0;
            vw_slp_s4_n <= 1'b0;
            vw_slp_s5_n <= 1'b0;
            vw_slp_lan_n <= 1'b0;
            vw_slp_wlan_n <= 1'b0;
        end
    else if (detect_putvwire && spiclk_cnt_done_hl && (rx_data_array_cnt == 3'h1) && ~malform_vw_packet_reg && vw_channel_ready) begin
            if (data_byte[0] == `VW_INDEX_2H && data_byte[1][4] == 1'b1) begin  // AND with mask bit
                vw_slp_s3_n <= data_byte[1][0];
            end

            if (data_byte[0] == `VW_INDEX_2H && data_byte[1][5] == 1'b1) begin
                vw_slp_s4_n <= data_byte[1][1];
            end

            if (data_byte[0] == `VW_INDEX_2H && data_byte[1][6] == 1'b1) begin
                vw_slp_s5_n <= data_byte[1][2];
            end

            if (data_byte[0] == `VW_INDEX_42H && data_byte[1][4] == 1'b1) begin
                vw_slp_lan_n <= data_byte[1][0];
            end

            if (data_byte[0] == `VW_INDEX_42H && data_byte[1][5] == 1'b1) begin
                vw_slp_wlan_n <= data_byte[1][1];
            end
        end else if (pec_mismatch_reg || (stop_det && vw_cut)) begin  // revert: bad CRC, or cut
            vw_slp_s3_n <= slp_s3_n;
            vw_slp_s4_n <= slp_s4_n;
            vw_slp_s5_n <= slp_s5_n;
            vw_slp_lan_n <= slp_lan_n;
            vw_slp_wlan_n <= slp_wlan_n;
        end
    end

    always_ff @(posedge clk) begin
        if (!vw_index_espi_reset_n) begin
            sus_stat_n <= 1'b0;
            pltrst_n <= 1'b0;
            oob_rst_warn <= 1'b0;
            sus_warn_n <= 1'b0;
            sus_pwrdn_ack <= 1'b0;
            slp_a_n <= 1'b0;
            pch_to_ec <= 8'h0;
        end else begin
            if (stop_det && !vw_cut) begin
                sus_stat_n <= vw_sus_stat_n;
                pltrst_n <= vw_pltrst_n;
                oob_rst_warn <= vw_oob_rst_warn;
                sus_warn_n <= vw_sus_warn_n;
                sus_pwrdn_ack <= vw_sus_pwrdn_ack;
                slp_a_n <= vw_slp_a_n;
                pch_to_ec <= vw_pch_to_ec;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!vw_index_espi_reset_n) begin
            vw_sus_stat_n <= 1'b0;
            vw_pltrst_n <= 1'b0;
            vw_oob_rst_warn <= 1'b0;
            vw_sus_warn_n <= 1'b0;
            vw_sus_pwrdn_ack <= 1'b0;
            vw_slp_a_n <= 1'b0;
            vw_pch_to_ec <= 8'h0;
        end
    else if (detect_putvwire && spiclk_cnt_done_hl && (rx_data_array_cnt == 3'h1) && ~malform_vw_packet_reg && vw_channel_ready) begin
            if (data_byte[0] == `VW_INDEX_3H && data_byte[1][4] == 1'b1) begin
                vw_sus_stat_n <= data_byte[1][0];
            end

            if (data_byte[0] == `VW_INDEX_3H && data_byte[1][5] == 1'b1) begin
                vw_pltrst_n <= data_byte[1][1];
            end

            if (data_byte[0] == `VW_INDEX_3H && data_byte[1][6] == 1'b1) begin
                vw_oob_rst_warn <= data_byte[1][2];
            end

            if (data_byte[0] == `VW_INDEX_41H && data_byte[1][4] == 1'b1) begin
                vw_sus_warn_n <= data_byte[1][0];
            end

            if (data_byte[0] == `VW_INDEX_41H && data_byte[1][5] == 1'b1) begin
                vw_sus_pwrdn_ack <= data_byte[1][1];
            end

            if (data_byte[0] == `VW_INDEX_41H && data_byte[1][7] == 1'b1) begin
                vw_slp_a_n <= data_byte[1][3];
            end

            if (data_byte[0] == `VW_INDEX_43H && data_byte[1][4] == 1'b1) begin
                vw_pch_to_ec[0] <= data_byte[1][0];
            end

            if (data_byte[0] == `VW_INDEX_43H && data_byte[1][5] == 1'b1) begin
                vw_pch_to_ec[1] <= data_byte[1][1];
            end

            if (data_byte[0] == `VW_INDEX_43H && data_byte[1][6] == 1'b1) begin
                vw_pch_to_ec[2] <= data_byte[1][2];
            end

            if (data_byte[0] == `VW_INDEX_43H && data_byte[1][7] == 1'b1) begin
                vw_pch_to_ec[3] <= data_byte[1][3];
            end

            if (data_byte[0] == `VW_INDEX_44H && data_byte[1][4] == 1'b1) begin
                vw_pch_to_ec[4] <= data_byte[1][0];
            end

            if (data_byte[0] == `VW_INDEX_44H && data_byte[1][5] == 1'b1) begin
                vw_pch_to_ec[5] <= data_byte[1][1];
            end

            if (data_byte[0] == `VW_INDEX_44H && data_byte[1][6] == 1'b1) begin
                vw_pch_to_ec[6] <= data_byte[1][2];
            end

            if (data_byte[0] == `VW_INDEX_44H && data_byte[1][7] == 1'b1) begin
                vw_pch_to_ec[7] <= data_byte[1][3];
            end
        end else if (pec_mismatch_reg || (stop_det && vw_cut)) begin  // revert: bad CRC, or cut
            vw_sus_stat_n <= sus_stat_n;
            vw_pltrst_n <= pltrst_n;
            vw_oob_rst_warn <= oob_rst_warn;
            vw_sus_warn_n <= sus_warn_n;
            vw_sus_pwrdn_ack <= sus_pwrdn_ack;
            vw_slp_a_n <= slp_a_n;
            vw_pch_to_ec <= pch_to_ec;
        end
    end

    always_ff @(posedge clk) begin
        if (!vw_index_plt_reset_n) begin
            host_rst_warn <= 1'b0;
            smiout_n <= 1'b1;
            nmiout_n <= 1'b1;
            host_c10 <= 1'b0;
        end else begin
            if (stop_det && !vw_cut) begin
                host_rst_warn <= vw_host_rst_warn;
                smiout_n <= vw_smiout_n;
                nmiout_n <= vw_nmiout_n;
                host_c10 <= vw_host_c10;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!vw_index_plt_reset_n) begin
            vw_host_rst_warn <= 1'b0;
            vw_smiout_n <= 1'b1;
            vw_nmiout_n <= 1'b1;
            vw_host_c10 <= 1'b0;
        end
    else if (detect_putvwire && spiclk_cnt_done_hl && (rx_data_array_cnt == 3'h1) && ~malform_vw_packet_reg && vw_channel_ready) begin
            if (data_byte[0] == `VW_INDEX_7H && data_byte[1][4] == 1'b1) begin
                vw_host_rst_warn <= data_byte[1][0];
            end

            if (data_byte[0] == `VW_INDEX_7H && data_byte[1][5] == 1'b1) begin
                vw_smiout_n <= data_byte[1][1];
            end

            if (data_byte[0] == `VW_INDEX_7H && data_byte[1][6] == 1'b1) begin
                vw_nmiout_n <= data_byte[1][2];
            end

            if (data_byte[0] == `VW_INDEX_47H && data_byte[1][4] == 1'b1) begin
                vw_host_c10 <= data_byte[1][0];
            end
        end else if (pec_mismatch_reg || (stop_det && vw_cut)) begin  // revert: bad CRC, or cut
            vw_host_rst_warn <= host_rst_warn;
            vw_smiout_n <= smiout_n;
            vw_nmiout_n <= nmiout_n;
            vw_host_c10 <= host_c10;
        end
    end

    //------------------------- SLAVE TO MASTER VWIRE PORT ---------------------
    // once the logical state of a virtual wire changes, this VW index and data will be stored in the TX FIFO
    // this VW message will get retrieve and send to eSPI master when the master issue GET_VWIRE
    // Edge shadows. Those of the wires outside the PLTRST# reset keep
    // following their inputs through the PLTRST# flush (what was lost is
    // found from the host's view instead); the IRQ ones restart with it.
    always_ff @(posedge clk) begin
        if (!vw_index_espi_reset_n) begin
            slave_boot_load_done_reg <= 1'b0;
            slave_boot_load_status_reg <= 1'b0;
            error_fatal_reg <= 1'b0;
            error_nonfatal_reg <= 1'b0;
            sus_ack_n_reg <= 1'b0;
            oob_rst_ack_reg <= 1'b0;
            wake_n_reg <= 1'b1;
            pme_n_reg <= 1'b1;
            ec_to_pch_reg <= 8'h0;
        end else if (vw_channel_ready) begin
            slave_boot_load_done_reg <= slave_boot_load_done;
            slave_boot_load_status_reg <= slave_boot_load_status;
            error_fatal_reg <= error_fatal;
            error_nonfatal_reg <= error_nonfatal;
            sus_ack_n_reg <= sus_ack_n;
            oob_rst_ack_reg <= oob_rst_ack;
            wake_n_reg <= wake_n;
            pme_n_reg <= pme_n;
            ec_to_pch_reg <= ec_to_pch;
        end
    end

    always_ff @(posedge clk) begin
        if (!vw_index_plt_reset_n) begin
            sci_n_reg <= 1'b1;
            smi_n_reg <= 1'b1;
            rcin_n_reg <= 1'b1;
            host_rst_ack_reg <= 1'b0;
        end else if (vw_channel_ready) begin
            sci_n_reg <= sci_n;
            smi_n_reg <= smi_n;
            rcin_n_reg <= rcin_n;
            host_rst_ack_reg <= host_rst_ack;
        end
    end

    always_ff @(posedge clk) begin
        if (vw_index_espi_reset_n && pltrst_epoch) begin
            // The PLTRST# flush: every wire outside the PLTRST# reset is sent
            // again if the host does not hold its level (the IRQs restart
            // through irq_evt_hold).
            slave_boot_load_done_c <= slave_boot_load_done != hv_boot_done;
            slave_boot_load_status_c <= slave_boot_load_status != hv_boot_status;
            error_fatal_c <= error_fatal != hv_err_fatal;
            error_nonfatal_c <= error_nonfatal != hv_err_nonfatal;
            oob_rst_ack_c <= oob_rst_ack != hv_oob_rst_ack;
            wake_n_c <= wake_n != hv_wake_n;
            pme_n_c <= pme_n != hv_pme_n;
            sus_ack_n_c <= sus_ack_n != hv_sus_ack_n;
            ec_to_pch_low_c <= ec_to_pch[3:0] != hv_ec_to_pch[3:0];
            ec_to_pch_high_c <= ec_to_pch[7:4] != hv_ec_to_pch[7:4];
        end else if (!vw_tx_reset_n) begin
            slave_boot_load_done_c <= 1'b0;
            slave_boot_load_status_c <= 1'b0;
            error_fatal_c <= 1'b0;
            error_nonfatal_c <= 1'b0;
            oob_rst_ack_c <= 1'b0;
            wake_n_c <= 1'b0;
            pme_n_c <= 1'b0;
            sus_ack_n_c <= 1'b0;
            ec_to_pch_low_c <= 1'b0;
            ec_to_pch_high_c <= 1'b0;
        end else if (vw_channel_ready) begin
            if (slave_boot_load_done != slave_boot_load_done_reg) slave_boot_load_done_c <= 1'b1;
            else if (sel_5) slave_boot_load_done_c <= 1'b0;

            if (slave_boot_load_status != slave_boot_load_status_reg)
                slave_boot_load_status_c <= 1'b1;
            else if (sel_5) slave_boot_load_status_c <= 1'b0;

            if (error_fatal != error_fatal_reg) error_fatal_c <= 1'b1;
            else if (sel_5) error_fatal_c <= 1'b0;

            if (error_nonfatal != error_nonfatal_reg) error_nonfatal_c <= 1'b1;
            else if (sel_5) error_nonfatal_c <= 1'b0;

            if (oob_rst_ack != oob_rst_ack_reg) oob_rst_ack_c <= 1'b1;
            else if (sel_4) oob_rst_ack_c <= 1'b0;

            if (wake_n != wake_n_reg) wake_n_c <= 1'b1;
            else if (sel_4) wake_n_c <= 1'b0;

            if (pme_n != pme_n_reg) pme_n_c <= 1'b1;
            else if (sel_4) pme_n_c <= 1'b0;

            if (sus_ack_n != sus_ack_n_reg) sus_ack_n_c <= 1'b1;
            else if (sel_40) sus_ack_n_c <= 1'b0;

            if (ec_to_pch[3:0] != ec_to_pch_reg[3:0]) ec_to_pch_low_c <= 1'b1;
            else if (sel_45) ec_to_pch_low_c <= 1'b0;

            if (ec_to_pch[7:4] != ec_to_pch_reg[7:4]) ec_to_pch_high_c <= 1'b1;
            else if (sel_46) ec_to_pch_high_c <= 1'b0;

            // A GET_VWIRE cut before its CRC lost its group: send again what
            // the host may not hold. Only ever sets a flag, so an update
            // still queued behind the lost group is not withdrawn.
            if (vw_abort) begin
                if (slave_boot_load_done != hv_boot_done) slave_boot_load_done_c <= 1'b1;
                if (slave_boot_load_status != hv_boot_status) slave_boot_load_status_c <= 1'b1;
                if (error_fatal != hv_err_fatal) error_fatal_c <= 1'b1;
                if (error_nonfatal != hv_err_nonfatal) error_nonfatal_c <= 1'b1;
                if (oob_rst_ack != hv_oob_rst_ack) oob_rst_ack_c <= 1'b1;
                if (wake_n != hv_wake_n) wake_n_c <= 1'b1;
                if (pme_n != hv_pme_n) pme_n_c <= 1'b1;
                if (sus_ack_n != hv_sus_ack_n) sus_ack_n_c <= 1'b1;
                if (ec_to_pch[3:0] != hv_ec_to_pch[3:0]) ec_to_pch_low_c <= 1'b1;
                if (ec_to_pch[7:4] != hv_ec_to_pch[7:4]) ec_to_pch_high_c <= 1'b1;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!vw_index_plt_reset_n) begin
            sci_n_c <= 1'b0;
            smi_n_c <= 1'b0;
            rcin_n_c <= 1'b0;
            host_rst_ack_c <= 1'b0;
        end else if (vw_channel_ready) begin
            if (sci_n != sci_n_reg) sci_n_c <= 1'b1;
            else if (sel_6) sci_n_c <= 1'b0;

            if (smi_n != smi_n_reg) smi_n_c <= 1'b1;
            else if (sel_6) smi_n_c <= 1'b0;

            if (rcin_n != rcin_n_reg) rcin_n_c <= 1'b1;
            else if (sel_6) rcin_n_c <= 1'b0;

            if (host_rst_ack != host_rst_ack_reg) host_rst_ack_c <= 1'b1;
            else if (sel_6) host_rst_ack_c <= 1'b0;
            // A lost index-6 group: send all four at their current levels.
            if (vw_abort && lost_6) begin
                sci_n_c <= 1'b1;
                smi_n_c <= 1'b1;
                rcin_n_c <= 1'b1;
                host_rst_ack_c <= 1'b1;
            end
        end
    end

    // detect state changes on VW
    always_ff @(posedge clk) begin
        if (!vw_tx_reset_n) begin
            index <= 8'h0;
            serve_index_0h <= 1'b0;
            serve_index_5h <= 1'b0;
            serve_index_81h <= 1'b0;
            serve_index_4h <= 1'b0;
            serve_index_6h <= 1'b0;
            serve_index_40h <= 1'b0;
            serve_index_45h <= 1'b0;
            serve_index_46h <= 1'b0;
        end else begin
            if (stage_ok && ~serve_index_0h && irq_go) begin
                index <= {7'h0, irq_evt_index};
                serve_index_0h <= 1'b1;
            end
    	else if (stage_ok && ~serve_index_5h && (slave_boot_load_done_c || slave_boot_load_status_c || error_fatal_c || error_nonfatal_c)) begin
                index <= `VW_INDEX_5H;
                serve_index_5h <= 1'b1;
            end else if (stage_ok && ~serve_index_81h && ext_valid) begin
                index <= vw_out_index;
                serve_index_81h <= 1'b1;
            end else if (stage_ok && ~serve_index_4h && (oob_rst_ack_c || wake_n_c || pme_n_c)) begin
                index <= `VW_INDEX_4H;
                serve_index_4h <= 1'b1;
            end
    	else if (stage_ok && ~serve_index_6h && (sci_n_c || smi_n_c || rcin_n_c || host_rst_ack_c)) begin
                index <= `VW_INDEX_6H;
                serve_index_6h <= 1'b1;
            end else if (stage_ok && ~serve_index_40h && sus_ack_n_c) begin
                index <= `VW_INDEX_40H;
                serve_index_40h <= 1'b1;
            end else if (stage_ok && ~serve_index_45h && ec_to_pch_low_c) begin
                index <= `VW_INDEX_45H;
                serve_index_45h <= 1'b1;
            end else if (stage_ok && ~serve_index_46h && ec_to_pch_high_c) begin
                index <= `VW_INDEX_46H;
                serve_index_46h <= 1'b1;
            end else if (put_fifo) begin
                serve_index_0h <= 1'b0;
                serve_index_5h <= 1'b0;
                serve_index_81h <= 1'b0;
                serve_index_4h <= 1'b0;
                serve_index_6h <= 1'b0;
                serve_index_40h <= 1'b0;
                serve_index_45h <= 1'b0;
                serve_index_46h <= 1'b0;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!vw_tx_reset_n) begin
            data <= 8'h0;
        end else begin
            if (stage_ok && ~serve_index_0h && irq_go) begin
                data <= irq_evt_data;
            end
        else if (stage_ok && ~serve_index_5h && (slave_boot_load_done_c || slave_boot_load_status_c || error_fatal_c || error_nonfatal_c)) begin
                if (slave_boot_load_done_c) begin
                    data[0] <= slave_boot_load_done;
                    data[4] <= 1'b1;
                end else begin
                    data[0] <= 1'b0;
                    data[4] <= 1'b0;
                end
                if (slave_boot_load_status_c) begin
                    data[3] <= slave_boot_load_status;
                    data[7] <= 1'b1;
                end else begin
                    data[3] <= 1'b0;
                    data[7] <= 1'b0;
                end
                // ERROR_FATAL (bit 1, valid bit 5), ERROR_NONFATAL (bit 2,
                // valid bit 6): sent with their valid bit when they change.
                data[1] <= error_fatal_c ? error_fatal : 1'b0;
                data[5] <= error_fatal_c;
                data[2] <= error_nonfatal_c ? error_nonfatal : 1'b0;
                data[6] <= error_nonfatal_c;
            end else if (stage_ok && ~serve_index_81h && ext_valid) begin
                data <= vw_out_data;  // a group from vw_out (vw_gpio)
            end else if (stage_ok && ~serve_index_4h && (oob_rst_ack_c || wake_n_c || pme_n_c)) begin
                if (oob_rst_ack_c) begin
                    data[0] <= oob_rst_ack;
                    data[4] <= 1'b1;
                end else begin
                    data[0] <= 1'b0;
                    data[4] <= 1'b0;
                end
                if (wake_n_c) begin
                    data[2] <= wake_n;
                    data[6] <= 1'b1;
                end else begin
                    data[2] <= 1'b0;
                    data[6] <= 1'b0;
                end
                if (pme_n_c) begin
                    data[3] <= pme_n;
                    data[7] <= 1'b1;
                end else begin
                    data[3] <= 1'b0;
                    data[7] <= 1'b0;
                end
                data[1] <= 1'b0;
                data[5] <= 1'b0;
            end
        else if (stage_ok && ~serve_index_6h && (sci_n_c || smi_n_c || rcin_n_c || host_rst_ack_c)) begin
                data[0] <= sci_n;
                data[1] <= smi_n;
                data[2] <= rcin_n;
                data[3] <= host_rst_ack;
                data[4] <= sci_n_c;
                data[5] <= smi_n_c;
                data[6] <= rcin_n_c;
                data[7] <= host_rst_ack_c;
            end else if (stage_ok && ~serve_index_40h && sus_ack_n_c) begin
                data[0] <= sus_ack_n;
                data[4] <= 1'b1;
                data[1] <= 1'b0;
                data[2] <= 1'b0;
                data[3] <= 1'b0;
                data[5] <= 1'b0;
                data[6] <= 1'b0;
                data[7] <= 1'b0;
            end else if (stage_ok && ~serve_index_45h && ec_to_pch_low_c) begin
                data[3:0] <= ec_to_pch[3:0];
                data[7:4] <= {4{1'b1}};
            end else if (stage_ok && ~serve_index_46h && ec_to_pch_high_c) begin
                data[3:0] <= ec_to_pch[7:4];
                data[7:4] <= {4{1'b1}};
            end else if (put_fifo) begin
                data <= 8'h0;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (!vw_tx_reset_n) begin
            put_fifo <= 1'b0;
        end else begin
            if (stage_ok && ~serve_index_0h && irq_go) begin
                put_fifo <= 1'b1;
            end else if (stage_ok && ~serve_index_5h && (slave_boot_load_done_c || slave_boot_load_status_c || error_fatal_c || error_nonfatal_c))
                put_fifo <= 1'b1;
            else if (stage_ok && ~serve_index_81h && ext_valid) put_fifo <= 1'b1;
            else if (stage_ok && ~serve_index_4h && (oob_rst_ack_c || wake_n_c || pme_n_c))
                put_fifo <= 1'b1;
            else if (stage_ok && ~serve_index_6h && (sci_n_c || smi_n_c || rcin_n_c || host_rst_ack_c))
                put_fifo <= 1'b1;
            else if (stage_ok && ~serve_index_40h && sus_ack_n_c) put_fifo <= 1'b1;
            else if (stage_ok && ~serve_index_45h && ec_to_pch_low_c) put_fifo <= 1'b1;
            else if (stage_ok && ~serve_index_46h && ec_to_pch_high_c) put_fifo <= 1'b1;
            else put_fifo <= 1'b0;
        end
    end

    // ---------------- Generic Host-to-Target groups (vw_in) ----------------
    // Every PUT_VWIRE group whose index this channel does not decode is written
    // to a ring as it arrives; when CS# rises (stop_det, while the frame's
    // pec_mismatch_reg and malform_vw_packet_reg still hold) the frame's
    // groups are committed if its CRC byte arrived and was good and the packet
    // was well formed, or dropped (the write pointer goes back to the last
    // commit). Committed groups leave on vw_in, one per clock. 128 entries
    // hold two frames of 64 groups.
    localparam int IN_DEPTH = 128;
    logic [15:0] in_ring[IN_DEPTH];
    logic [6:0] in_wr, in_commit, in_rd;
    wire in_decoded = data_byte[0] inside {`VW_INDEX_2H, `VW_INDEX_3H, `VW_INDEX_7H,
        `VW_INDEX_41H, `VW_INDEX_42H, `VW_INDEX_43H, `VW_INDEX_44H, `VW_INDEX_47H};
    wire in_group = vw_group_rx;
    always_ff @(posedge clk) begin
        if (in_group && !in_decoded && (in_wr + 7'd1 != in_rd))
            in_ring[in_wr] <= {data_byte[0], data_byte[1]};
    end
    always_ff @(posedge clk) begin
        if (!vw_index_espi_reset_n) begin
            in_wr <= '0;
            in_commit <= '0;
            in_rd <= '0;
            vw_in_valid <= 1'b0;
            vw_in_index <= 8'h00;
            vw_in_data <= 8'h00;
        end else begin
            if (in_group && !in_decoded && (in_wr + 7'd1 != in_rd)) in_wr <= in_wr + 7'd1;
            if (stop_det) begin
                if (pec_mismatch_reg || malform_vw_packet_reg || vw_cut) in_wr <= in_commit;
                else in_commit <= in_wr;
            end
            vw_in_valid <= 1'b0;
            if (in_rd != in_commit) begin
                vw_in_valid <= 1'b1;
                {vw_in_index, vw_in_data} <= in_ring[in_rd];
                in_rd <= in_rd + 7'd1;
            end
        end
    end

    espi_fifo #(
        .DSIZE (16),
        .DEPTH (VW_FIFO_SIZE),
        .WIDTHU(VW_FIFO_WIDTHU),
        .FAMILY(DEVICE_FAMILY)
    ) vw_channel_inst (
        .clk  (clk),
        .rst_n(vw_tx_reset_n),
        .put  (put_fifo && ~full),
        .get  (pop_fifo),
        .wdata({data, index}),
        .full (full),
        .empty(empty),
        .rdata({vw_data, vw_index}),
        .usedw(vw_count_num)
    );
    //------------------------- SLAVE TO MASTER VWIRE PORT ---------------------

endmodule

`default_nettype wire
