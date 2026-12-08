`timescale 1 ps / 1 ps
`default_nettype none

module espi_dummy (
    input wire clk,
    input wire reset,

    input wire [7:0] pc_conduit_pc_port80_out,

    output logic [7:0] vw_conduit_ec_to_pch,
    input  wire        vw_conduit_host_c10,
    input  wire        vw_conduit_pltrst_n,
    output logic       vw_conduit_host_rst_ack,
    input  wire        vw_conduit_host_rst_warn,
    input  wire        vw_conduit_nmiout_n,
    output logic       vw_conduit_oob_rst_ack,
    input  wire        vw_conduit_oob_rst_warn,
    input  wire  [7:0] vw_conduit_pch_to_ec,
    output logic       vw_conduit_pme_n,
    output logic       vw_conduit_rcin_n,
    output logic       vw_conduit_rsmrst_n,
    output logic       vw_conduit_sci_n,
    output logic       vw_conduit_slave_boot_load_done,
    output logic       vw_conduit_slave_boot_load_status,
    input  wire        vw_conduit_slp_a_n,
    input  wire        vw_conduit_slp_lan_n,
    input  wire        vw_conduit_slp_s3_n,
    input  wire        vw_conduit_slp_s4_n,
    input  wire        vw_conduit_slp_s5_n,
    input  wire        vw_conduit_slp_wlan_n,
    output logic       vw_conduit_smi_n,
    input  wire        vw_conduit_smiout_n,
    output logic       vw_conduit_sus_ack_n,
    input  wire        vw_conduit_sus_pwrdn_ack,
    input  wire        vw_conduit_sus_stat_n,
    input  wire        vw_conduit_sus_warn_n,
    output logic       vw_conduit_wake_n,
    output logic [7:0] vw_conduit_vw_irq0,
    output logic [7:0] vw_conduit_vw_irq1
);

    logic pltrst_d;
    logic [2:0] irq_step;
    logic [3:0] irq_hold;
    logic [11:0] irq_wait;
    logic [7:0] irq_value;

    always_comb begin
        irq_value = 8'h00;
        unique case (irq_step)
            3'd1: irq_value = 8'h84;
            3'd2: irq_value = 8'h04;
            3'd3: irq_value = 8'h83;
            3'd4: irq_value = 8'h03;
            default: irq_value = 8'h00;
        endcase
    end

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            vw_conduit_ec_to_pch <= '0;
            vw_conduit_host_rst_ack <= 1'b0;
            vw_conduit_oob_rst_ack <= 1'b0;
            vw_conduit_pme_n <= 1'b1;
            vw_conduit_rcin_n <= 1'b1;
            vw_conduit_rsmrst_n <= 1'b0;
            vw_conduit_sci_n <= 1'b1;
            vw_conduit_slave_boot_load_done <= 1'b0;
            vw_conduit_slave_boot_load_status <= 1'b0;
            vw_conduit_smi_n <= 1'b1;
            vw_conduit_sus_ack_n <= 1'b0;
            vw_conduit_wake_n <= 1'b1;
            vw_conduit_vw_irq0 <= '0;
            vw_conduit_vw_irq1 <= '0;
            pltrst_d <= 1'b0;
            irq_step <= 3'd0;
            irq_hold <= 4'd0;
            irq_wait <= 12'd0;
        end else begin
            vw_conduit_ec_to_pch <= '0;
            vw_conduit_oob_rst_ack <= 1'b0;
            vw_conduit_pme_n <= 1'b1;
            vw_conduit_rcin_n <= 1'b1;
            vw_conduit_rsmrst_n <= 1'b1;
            vw_conduit_sci_n <= 1'b1;
            vw_conduit_slave_boot_load_done <= 1'b1;
            vw_conduit_slave_boot_load_status <= 1'b1;
            vw_conduit_smi_n <= 1'b1;
            vw_conduit_sus_ack_n <= 1'b0;
            vw_conduit_wake_n <= 1'b1;
            vw_conduit_host_rst_ack <= vw_conduit_host_rst_warn;
            vw_conduit_vw_irq1 <= 8'h01;
            pltrst_d <= vw_conduit_pltrst_n;
            if (!vw_conduit_pltrst_n) begin
                irq_step <= 3'd0;
                irq_hold <= 4'd0;
                irq_wait <= 12'd0;
            end else if (!pltrst_d && irq_step == 3'd0 && irq_wait == 12'd0) begin
                irq_wait <= 12'd800;
            end else if (irq_wait > 12'd1) begin
                irq_wait <= irq_wait - 12'd1;
            end else if (irq_wait == 12'd1) begin
                irq_wait <= 12'd0;
                irq_step <= 3'd1;
                irq_hold <= 4'd8;
            end else if (irq_hold != 4'd0) begin
                irq_hold <= irq_hold - 4'd1;
            end else if (irq_step != 3'd0 && irq_step < 3'd4) begin
                irq_step <= irq_step + 3'd1;
                irq_hold <= 4'd8;
            end
            vw_conduit_vw_irq0 <= irq_value;
        end
    end

endmodule
