// LTPI GPIO and server boot control for the Avenue City board.
module avenue_city_ltpi_gpio_control (
    // Control.
    input wire clk_i,
    input wire reset_n_i,

    // DC-SCM inputs.
    input wire scm_aux_pg_i,   // PG from SCM VRs, optionally PLL_LOCK
    input wire hpm_stby_rdy_i,

    // DC-SCM outputs.
    output wire hpm_stby_en_o,
    output wire hpm_stby_rst_n_o,

    // BMC host power control, high = button held.
    input wire bmc_pwr_btn_i,
    input wire bmc_rst_btn_i,

    // Host status for the BMC.
    output wire host_ps_pwrok_o,
    output wire host_s0_pwrok_o,
    output wire fp_pwr_btn_n_o,
    output wire fp_rst_btn_n_o,

    // PORT80 data
    input wire [7:0] port80_data_i,

    // LTPI inputs.
    input wire [111:0] gpio_i,

    // LTPI outputs.
    output reg [111:0] gpio_o
);

    reg [1:0] scm_aux_pg_sync;
    reg [1:0] hpm_stby_rdy_sync;
    reg [1:0] cpu0_pwr_btn_n_sync;
    reg [1:0] bmc_pwr_btn_sync;
    reg [1:0] bmc_rst_btn_sync;
    // LTPI GPIOs read 0 until the HPM's frames arrive, which looks like a held
    // (active-low) button; trust a button only once it was seen released.
    reg fp_pwr_btn_valid;
    reg fp_rst_btn_valid;
    (* syn_async_reg = 1 *) reg [1:0] cpu0_pltrst_n_sync;
    (* syn_async_reg = 1 *) reg [1:0] cpu1_pltrst_n_sync;
    (* syn_async_reg = 1 *) reg [111:0] gpio_meta;
    (* syn_async_reg = 1 *) reg [111:0] gpio_sync;
    reg hpm_stby_reset_released;
    reg power_on_request;
    reg wSURPTISE_RESET;
    reg [1:0] caterr_state;
    reg [1:0] cpu0_caterr_requested_code;
    reg [1:0] cpu1_caterr_requested_code;
    reg [15:0] caterr_startup_count;
    reg [15:0] caterr_count;

    localparam [15:0] CATERR_GUARD_CYCLES = 16'd39999;  // 1 ms at 40 MHz.
    localparam [1:0] CATERR_WAIT_INITIAL_CLEAR = 2'd0;
    localparam [1:0] CATERR_ARMED = 2'd1;
    localparam [1:0] CATERR_RESET_REQUEST = 2'd2;
    localparam [1:0] CATERR_REQUEST_GAP = 2'd3;

    wire caterr_ready = hpm_stby_reset_released && scm_aux_pg_sync[1] &&
                        (caterr_startup_count == CATERR_GUARD_CYCLES);
    wire [1:0] cpu0_caterr_code = gpio_sync[23:22];
    wire [1:0] cpu1_caterr_code = gpio_sync[19:18];
    wire caterr_clear = (cpu0_caterr_code == 2'b00) && (cpu1_caterr_code == 2'b00);
    wire caterr_pending = (((cpu0_caterr_code == 2'b01) ||
                            (cpu0_caterr_code == 2'b10)) &&
                           (cpu0_caterr_code != cpu0_caterr_requested_code)) ||
                          (((cpu1_caterr_code == 2'b01) ||
                            (cpu1_caterr_code == 2'b10)) &&
                           (cpu1_caterr_code != cpu1_caterr_requested_code));

    wire pltrst_forward_en = hpm_stby_reset_released && scm_aux_pg_sync[1];

    wire fp_pwr_pressed = fp_pwr_btn_valid && !cpu0_pwr_btn_n_sync[1];
    wire fp_rst_pressed = fp_rst_btn_valid && !gpio_sync[50];

    // Signal names below match HPM gpio_out (SCM -> HPM).
    always @* begin
        gpio_o = 112'b0;
        gpio_o[77] = 1'b1;  // FM_TTK_SPI_EN_RJC_N_IN
        gpio_o[76] = 1'b1;  // PFR_DEBUG_JUMPER_RJC_N_IN
        gpio_o[75] = 1'b1;  // PFR_FORCE_RECOVERY_RJC_N_IN
        gpio_o[74] = hpm_stby_reset_released;  // wFM_BMC_INIT_DONE
        gpio_o[72] = hpm_stby_reset_released;  // wFM_CPU1_INTR_CLK_CONFDONE
        gpio_o[47] = wSURPTISE_RESET;  // wSURPRISE_RESET
        gpio_o[46] = !hpm_stby_reset_released;  // wH_CPU0_TRUSTED_LVC1_R_N
        gpio_o[45] = !hpm_stby_reset_released || !(fp_rst_pressed || bmc_rst_btn_sync[1]); // FM_RST_BTN_OUT_CPU0_PLD_N_OE
        gpio_o[43] = 1'b1;  // RST_PE_SLOT_I2C_MUX_R_N
        gpio_o[42] = 1'b1;  // RST_BMC_HSBP_MUX_R_N
        gpio_o[41] = !power_on_request;  // wFM_BMC_ONCTL_N
        gpio_o[40] = !hpm_stby_reset_released || !(fp_pwr_pressed || bmc_pwr_btn_sync[1]); // FM_PWR_BTN_OUT_CPU0_PLD_N_OE
        gpio_o[38] = 1'b1;  // FP_ID_LED_N
        gpio_o[37] = 1'b1;  // FP_LED_STATUS_AMBER_N
        gpio_o[36] = 1'b1;  // FP_LED_STATUS_GREEN_N
        gpio_o[32] = 1'b1;  // FM_BMC_CPU_FBRK_OUT_R_N
        gpio_o[21] = pltrst_forward_en && cpu0_pltrst_n_sync[1];  // RST_PLTRST_CPU0_PLD_R_N
        gpio_o[20] = pltrst_forward_en && cpu1_pltrst_n_sync[1];  // RST_PLTRST_CPU1_PLD_R_N
        gpio_o[19] = hpm_stby_reset_released;  // wAUX_PWRGD_CPU0_SCM
        gpio_o[18] = hpm_stby_reset_released;  // wAUX_PWRGD_CPU1_SCM
        gpio_o[15:8] = port80_data_i;  // BIOS POST CODES
    end

    assign hpm_stby_en_o = scm_aux_pg_sync[1] || hpm_stby_reset_released;
    assign hpm_stby_rst_n_o = hpm_stby_reset_released;

    // HPM gpio_in names (HPM -> SCM).
    assign host_ps_pwrok_o = gpio_sync[69];  // wPWRGD_PS_PWROK_CPU_PLD_R
    assign host_s0_pwrok_o = gpio_sync[90];  // PWRGD_S0_PWROK_CPU0_R
    assign fp_pwr_btn_n_o = !fp_pwr_pressed;  // wFpPwrBtnSyncLvds_n
    assign fp_rst_btn_n_o = !fp_rst_pressed;  // wFpRstBtnSyncLvds_n

    // CATERR-triggered HPM warm-reset request.
    always @(posedge clk_i or negedge reset_n_i) begin
        if (!reset_n_i) begin
            wSURPTISE_RESET <= 1'b0;
            caterr_state <= CATERR_WAIT_INITIAL_CLEAR;
            cpu0_caterr_requested_code <= 2'b00;
            cpu1_caterr_requested_code <= 2'b00;
            caterr_startup_count <= 16'd0;
            caterr_count <= 16'd0;
        end else begin
            if (!hpm_stby_reset_released || !scm_aux_pg_sync[1]) caterr_startup_count <= 16'd0;
            else if (!caterr_ready) caterr_startup_count <= caterr_startup_count + 1'b1;

            // Limit the request pulse to 1 ms.
            if (caterr_state == CATERR_RESET_REQUEST) begin
                if ((caterr_count == CATERR_GUARD_CYCLES) || (caterr_ready && caterr_clear)) begin
                    wSURPTISE_RESET <= 1'b0;
                    caterr_state <= CATERR_REQUEST_GAP;
                    caterr_count <= 16'd0;
                end else begin
                    caterr_count <= caterr_count + 1'b1;
                end
            end else if (!caterr_ready) begin
                caterr_count <= 16'd0;
            end else begin
                case (caterr_state)
                    CATERR_WAIT_INITIAL_CLEAR: begin
                        if (!caterr_clear) caterr_count <= 16'd0;
                        else if (caterr_count == CATERR_GUARD_CYCLES) begin
                            caterr_state <= CATERR_ARMED;
                            caterr_count <= 16'd0;
                        end else caterr_count <= caterr_count + 1'b1;
                    end
                    CATERR_ARMED: begin
                        if (caterr_pending) begin
                            wSURPTISE_RESET <= 1'b1;
                            caterr_state <= CATERR_RESET_REQUEST;
                            cpu0_caterr_requested_code <= cpu0_caterr_code;
                            cpu1_caterr_requested_code <= cpu1_caterr_code;
                            caterr_count <= 16'd0;
                        end else if (!caterr_clear) begin
                            caterr_count <= 16'd0;
                        end else if (caterr_count == CATERR_GUARD_CYCLES) begin
                            cpu0_caterr_requested_code <= 2'b00;
                            cpu1_caterr_requested_code <= 2'b00;
                        end else begin
                            caterr_count <= caterr_count + 1'b1;
                        end
                    end
                    CATERR_REQUEST_GAP: begin
                        if (caterr_count == CATERR_GUARD_CYCLES) begin
                            caterr_state <= CATERR_ARMED;
                            caterr_count <= 16'd0;
                        end else begin
                            caterr_count <= caterr_count + 1'b1;
                        end
                    end
                    default: begin
                        wSURPTISE_RESET <= 1'b0;
                        caterr_state <= CATERR_WAIT_INITIAL_CLEAR;
                        caterr_count <= 16'd0;
                    end
                endcase
            end
        end
    end

    always @(posedge clk_i or negedge reset_n_i) begin
        if (!reset_n_i) begin
            scm_aux_pg_sync <= 2'b00;
            hpm_stby_rdy_sync <= 2'b00;
            cpu0_pwr_btn_n_sync <= 2'b11;
            bmc_pwr_btn_sync <= 2'b00;
            bmc_rst_btn_sync <= 2'b00;
            fp_pwr_btn_valid <= 1'b0;
            fp_rst_btn_valid <= 1'b0;
            cpu0_pltrst_n_sync <= 2'b00;
            cpu1_pltrst_n_sync <= 2'b00;
            gpio_meta <= 112'b0;
            gpio_sync <= 112'b0;
            hpm_stby_reset_released <= 1'b0;
            power_on_request <= 1'b0;
        end else begin
            scm_aux_pg_sync <= {scm_aux_pg_sync[0], scm_aux_pg_i};
            hpm_stby_rdy_sync <= {hpm_stby_rdy_sync[0], hpm_stby_rdy_i};
            cpu0_pwr_btn_n_sync <= {cpu0_pwr_btn_n_sync[0], gpio_i[51]};
            bmc_pwr_btn_sync <= {bmc_pwr_btn_sync[0], bmc_pwr_btn_i};
            bmc_rst_btn_sync <= {bmc_rst_btn_sync[0], bmc_rst_btn_i};
            cpu0_pltrst_n_sync <= {cpu0_pltrst_n_sync[0], gpio_i[72]};
            cpu1_pltrst_n_sync <= {cpu1_pltrst_n_sync[0], gpio_i[71]};
            gpio_meta <= gpio_i;
            gpio_sync <= gpio_meta;

            if (scm_aux_pg_sync[1] && hpm_stby_rdy_sync[1]) begin
                hpm_stby_reset_released <= 1'b1;
            end

            if (!scm_aux_pg_sync[1]) begin
                fp_pwr_btn_valid <= 1'b0;
                fp_rst_btn_valid <= 1'b0;
            end else begin
                if (cpu0_pwr_btn_n_sync[1]) fp_pwr_btn_valid <= 1'b1;
                if (gpio_sync[50]) fp_rst_btn_valid <= 1'b1;
            end

            if (scm_aux_pg_sync[1] && hpm_stby_reset_released &&
                (fp_pwr_pressed || bmc_pwr_btn_sync[1]))
                power_on_request <= 1'b1;
        end
    end

endmodule
