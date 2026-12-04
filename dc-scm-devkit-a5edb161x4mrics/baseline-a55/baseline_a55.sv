`timescale 1 ps / 1 ps
`default_nettype none

module baseline_a55 (
    // HPS EMIF
    output wire        emif_hps_emif_mem_0_mem_ck_t,
    output wire        emif_hps_emif_mem_0_mem_ck_c,
    output wire [ 1:0] emif_hps_emif_mem_0_mem_cke,
    output wire        emif_hps_emif_mem_0_mem_reset_n,
    input  wire        emif_hps_emif_oct_0_oct_rzqin,
    input  wire        emif_hps_emif_ref_clk_0_clk,
    inout  wire [ 3:0] emif_hps_emif_mem_0_mem_dqs_t,
    inout  wire [ 3:0] emif_hps_emif_mem_0_mem_dqs_c,
    inout  wire [31:0] emif_hps_emif_mem_0_mem_dq,
    output wire [ 1:0] emif_hps_emif_mem_0_mem_cs,
    output wire [ 5:0] emif_hps_emif_mem_0_mem_ca,
    inout  wire [ 3:0] emif_hps_emif_mem_0_mem_dmi,
    //
    // HPS IO48 Peripherals
    inout  wire        hps_usb1_DATA0,
    inout  wire        hps_usb1_DATA1,
    inout  wire        hps_usb1_DATA2,
    inout  wire        hps_usb1_DATA3,
    inout  wire        hps_usb1_DATA4,
    inout  wire        hps_usb1_DATA5,
    inout  wire        hps_usb1_DATA6,
    inout  wire        hps_usb1_DATA7,
    input  wire        hps_usb1_CLK,
    output wire        hps_usb1_STP,
    input  wire        hps_usb1_DIR,
    input  wire        hps_usb1_NXT,
    output wire        hps_sdmmc_CCLK,
    inout  wire        hps_sdmmc_CMD,
    inout  wire        hps_sdmmc_D0,
    inout  wire        hps_sdmmc_D1,
    inout  wire        hps_sdmmc_D2,
    inout  wire        hps_sdmmc_D3,
    input  wire        hps_uart0_RX,
    output wire        hps_uart0_TX,
    inout  wire        hps_i2c0_SDA,
    inout  wire        hps_i2c0_SCL,
    inout  wire        hps_i3c0_SDA,
    inout  wire        hps_i3c0_SCL,
    inout  wire        o_usb1_ulpi_reset_n,
    inout  wire        SDCARD_PRSNT,
    inout  wire        ETH1_RESETn,
    inout  wire        FAN_EN,
    //
    // HPS External Oscillator
    input  wire        hps_osc_clk,
    //
    // DC-SCM and front-panel signals routed through MitySOM J1 HVIO
    input  wire        DC_SCM_STBY_RDY,
    output wire        DC_SCM_STBY_RST,
    output wire        DC_SCM_STBY_EN,
    output wire        LTPI_TX_DATA,
    output wire        LTPI_TX_DATA_N,
    output wire        LTPI_TX_CLK,
    output wire        LTPI_TX_CLK_N,
    input  wire        LTPI_RX_DATA,
    input  wire        LTPI_RX_DATA_N,
    input  wire        LTPI_RX_CLK,
    input  wire        LTPI_RX_CLK_N,
    inout  wire [ 4:0] LTPI_I2C_SCL,
    inout  wire [ 4:0] LTPI_I2C_SDA,
    input  wire        DC_SCM_INTRUSION,
    input  wire        PECI_ALERT,
    input  wire        PCIE_PWR_EN,
    input  wire        PCIE_DET_WAKE,
    input  wire        PCIE_CLKREQ_N,
    input  wire        PCIE_RST_B,
    // ethernet signals routed through MitySOM J1 HVIO
    output wire        GBE_TX_CTL,
    input  wire        GBE_RX_CTL,
    output wire        GBE_TXD0,
    output wire        GBE_TXD1,
    output wire        GBE_TXD2,
    output wire        GBE_TXD3,
    input  wire        GBE_RXD0,
    input  wire        GBE_RXD1,
    input  wire        GBE_RXD2,
    input  wire        GBE_RXD3,
    output wire        GBE_TX_CLK,
    input  wire        GBE_RX_CLK,
    // Ethernet MDIO management signals
    inout  wire        GBE_MDIO,
    output wire        GBE_MDC,
    inout  wire        DC_SCM_I2C0_SCL,
    inout  wire        DC_SCM_I2C0_SDA,
    inout  wire        DC_SCM_I2C1_SCL,
    inout  wire        DC_SCM_I2C1_SDA,
    inout  wire        DC_SCM_I2C2_SCL,
    inout  wire        DC_SCM_I2C2_SDA,
    inout  wire        DC_SCM_I2C3_SCL,
    inout  wire        DC_SCM_I2C3_SDA,
    inout  wire        DC_SCM_I2C4_SCL,
    inout  wire        DC_SCM_I2C4_SDA,
    inout  wire        DC_SCM_I2C5_SCL,
    inout  wire        DC_SCM_I2C5_SDA,
    inout  wire        DC_SCM_I2C6_SCL,
    inout  wire        DC_SCM_I2C6_SDA,
    inout  wire        DC_SCM_I2C7_SCL,
    inout  wire        DC_SCM_I2C7_SDA,
    inout  wire        DC_SCM_I2C8_SCL,
    inout  wire        DC_SCM_I2C8_SDA,
    inout  wire        DC_SCM_I2C9_SCL,
    inout  wire        DC_SCM_I2C9_SDA,
    inout  wire        DC_SCM_I2C_I3C12_SCL,
    inout  wire        DC_SCM_I2C_I3C12_SDA,
    inout  wire        DC_SCM_I2C_I3C13_SCL,
    inout  wire        DC_SCM_I2C_I3C13_SDA,
    inout  wire        DC_SCM_I2C_I3C14_SCL,
    inout  wire        DC_SCM_I2C_I3C14_SDA,
    inout  wire        DC_SCM_I2C_I3C15_SCL,
    inout  wire        DC_SCM_I2C_I3C15_SDA,
    inout  wire        DC_SCM_I2C_I3C16_SCL,
    inout  wire        DC_SCM_I2C_I3C16_SDA,
    inout  wire        DC_SCM_I2C_I3C17_SCL,
    inout  wire        DC_SCM_I2C_I3C17_SDA,
    inout  wire        I2C_I3C18_SCL,
    inout  wire        I2C_I3C18_SDA,
    inout  wire        I2C_I3C19_SCL,
    inout  wire        I2C_I3C19_SDA,
    inout  wire        DC_SCM_ESPI_IO0,
    inout  wire        DC_SCM_ESPI_IO1,
    inout  wire        DC_SCM_ESPI_IO2,
    inout  wire        DC_SCM_ESPI_IO3,
    inout  wire        DC_SCM_ESPI_SCK,
    inout  wire        DC_SCM_ESPI_RESET_N,
    inout  wire        DC_SCM_ESPI_ALERT0_N,
    inout  wire        DC_SCM_ESPI_CS0_N,
    inout  wire        DC_SCM_SPI_SCMCNTRL_SCK,
    inout  wire        DC_SCM_SPI_SCMCNTRL_CS0_N,
    inout  wire        DC_SCM_SPI_SCMCNTRL_CS1_N,
    inout  wire        DC_SCM_SPI_SCMCNTRL_DO,
    inout  wire        DC_SCM_SPI_SCMCNTRL_DI,
    inout  wire        DC_SCM_NC_SI_TX_EN,
    inout  wire        DC_SCM_NC_SI_REF_CLK,
    inout  wire        DC_SCM_NC_SI_CRS_DV,
    inout  wire        DC_SCM_NC_SI_TXD0,
    inout  wire        DC_SCM_NC_SI_TXD1,
    inout  wire        DC_SCM_NC_SI_RXD0,
    inout  wire        DC_SCM_NC_SI_RXD1,
    inout  wire        SOFT_USB_D_P,
    inout  wire        SOFT_USB_D_N,
    inout  wire        DP_AUX_DRV_OE,
    inout  wire        DP_AUX_DRV_OUT,
    inout  wire        DP_AUX_DRV_IN,
    inout  wire        DP_CONFIG1,
    inout  wire        DP_HPD,
    inout  wire        QSPI_ISO_SW,
    inout  wire        RESET_N,
    inout  wire        DEBUG1_BTN_N,
    inout  wire        DEBUG2_BTN_N,
    inout  wire        DEBUG_LED_1_N,
    inout  wire        DEBUG_LED_2_N,
    inout  wire        LED0,
    inout  wire        LED1,
    inout  wire        LED2,
    inout  wire        JTAG_TCK,
    inout  wire        JTAG_TDI,
    inout  wire        JTAG_TDO,
    inout  wire        JTAG_TMS,
    inout  wire        JTAG_TRST,
    inout  wire        TPM_MUX_SEL,
    inout  wire        UART_1V8_RX,
    inout  wire        UART_1V8_TX
);
    // Clock and Reset
    wire sys_clk_100;
    wire sys_clk_100_reset_n;
    wire [31:0] niosv_pio_in;
    wire fpga_reset_n;
    assign fpga_reset_n = 1'b1;

    // Set this bit to enable the NiosV firmware. Disabled by default.
    wire nios_enable = 1'b0;
    assign niosv_pio_in = {31'b0, nios_enable};

    // Tie off all fabric to HPS interrupts
    wire [30:0] fpga2hps_interrupts;
    assign fpga2hps_interrupts = '0;

    wire [3:0] gbe_rgmii_rxd;
    wire [3:0] gbe_rgmii_txd;

    assign gbe_rgmii_rxd = {GBE_RXD3, GBE_RXD2, GBE_RXD1, GBE_RXD0};
    assign {GBE_TXD3, GBE_TXD2, GBE_TXD1, GBE_TXD0} = gbe_rgmii_txd;

    wire emac1_mdc;
    wire emac1_mdi;
    wire emac1_mdo;
    wire emac1_mdoe;

    assign GBE_MDC = emac1_mdc;
    assign GBE_MDIO = emac1_mdoe ? emac1_mdo : 1'bz;
    assign emac1_mdi = GBE_MDIO;

    wire ref_clk_25m;
    wire [111:0] ltpi_gpio_i;
    wire [111:0] ltpi_gpio_o;
    wire ltpi_link_aligned;
    wire ltpi_pll_locked;
    wire [3:0] ltpi_local_link_state;
    wire ltpi_nl_gpio_stable;
    wire ltpi_init_done;
    wire [4:0] ltpi_err;
    reg [4:0] ltpi_err_sticky;
    reg ltpi_aligned_sticky;
    reg [3:0] ltpi_state_max;
    wire [31:0] ltpi_pio_inputs;
    wire [31:0] ltpi_pio_outputs;

    assign ltpi_init_done = (ltpi_local_link_state == 4'd4);
    assign ltpi_pio_inputs[3:0] = ltpi_local_link_state;
    assign ltpi_pio_inputs[4] = ltpi_pll_locked;
    assign ltpi_pio_inputs[5] = ltpi_link_aligned;
    assign ltpi_pio_inputs[6] = ltpi_nl_gpio_stable;
    assign ltpi_pio_inputs[7] = ltpi_init_done;
    assign ltpi_pio_inputs[12:8] = ltpi_err;
    assign ltpi_pio_inputs[13] = PECI_ALERT;
    assign ltpi_pio_inputs[15:14] = 2'b0;
    assign ltpi_pio_inputs[20:16] = ltpi_err_sticky;
    assign ltpi_pio_inputs[21] = ltpi_aligned_sticky;
    assign ltpi_pio_inputs[23:22] = 2'b0;
    assign ltpi_pio_inputs[27:24] = ltpi_state_max;

    always @(posedge ref_clk_25m) begin
        if (ltpi_pio_outputs[0]) begin
            ltpi_err_sticky <= 5'b0;
            ltpi_aligned_sticky <= 1'b0;
            ltpi_state_max <= 4'b0;
        end else begin
            ltpi_err_sticky <= ltpi_err_sticky | ltpi_err;
            ltpi_aligned_sticky <= ltpi_aligned_sticky | ltpi_link_aligned;
            if ((ltpi_local_link_state > ltpi_state_max) && (ltpi_local_link_state <= 4'd4))
                ltpi_state_max <= ltpi_local_link_state;
        end
    end

    wire [2:0] i2c_mux_sel;
    logic i2c0_scl_in;
    logic i2c0_scl_oe;
    logic i2c0_sda_in;
    logic i2c0_sda_oe;
    assign i2c_mux_sel = ltpi_pio_outputs[5:3];
    assign LTPI_I2C_SCL[0] = (i2c_mux_sel == 0 && i2c0_scl_oe) ? 1'b0 : 1'bz;
    assign LTPI_I2C_SDA[0] = (i2c_mux_sel == 0 && i2c0_sda_oe) ? 1'b0 : 1'bz;
    assign LTPI_I2C_SCL[1] = (i2c_mux_sel == 1 && i2c0_scl_oe) ? 1'b0 : 1'bz;
    assign LTPI_I2C_SDA[1] = (i2c_mux_sel == 1 && i2c0_sda_oe) ? 1'b0 : 1'bz;
    assign LTPI_I2C_SCL[2] = (i2c_mux_sel == 2 && i2c0_scl_oe) ? 1'b0 : 1'bz;
    assign LTPI_I2C_SDA[2] = (i2c_mux_sel == 2 && i2c0_sda_oe) ? 1'b0 : 1'bz;
    assign LTPI_I2C_SCL[3] = (i2c_mux_sel == 3 && i2c0_scl_oe) ? 1'b0 : 1'bz;
    assign LTPI_I2C_SDA[3] = (i2c_mux_sel == 3 && i2c0_sda_oe) ? 1'b0 : 1'bz;
    assign LTPI_I2C_SCL[4] = (i2c_mux_sel == 4 && i2c0_scl_oe) ? 1'b0 : 1'bz;
    assign LTPI_I2C_SDA[4] = (i2c_mux_sel == 4 && i2c0_sda_oe) ? 1'b0 : 1'bz;
    assign DC_SCM_I2C_I3C12_SCL = (i2c_mux_sel == 5 && i2c0_scl_oe) ? 1'b0 : 1'bz;
    assign DC_SCM_I2C_I3C12_SDA = (i2c_mux_sel == 5 && i2c0_sda_oe) ? 1'b0 : 1'bz;

    always_comb begin
        if (i2c_mux_sel == 0) begin
            i2c0_scl_in = LTPI_I2C_SCL[0];
            i2c0_sda_in = LTPI_I2C_SDA[0];
        end else if (i2c_mux_sel == 1) begin
            i2c0_scl_in = LTPI_I2C_SCL[1];
            i2c0_sda_in = LTPI_I2C_SDA[1];
        end else if (i2c_mux_sel == 2) begin
            i2c0_scl_in = LTPI_I2C_SCL[2];
            i2c0_sda_in = LTPI_I2C_SDA[2];
        end else if (i2c_mux_sel == 3) begin
            i2c0_scl_in = LTPI_I2C_SCL[3];
            i2c0_sda_in = LTPI_I2C_SDA[3];
        end else if (i2c_mux_sel == 4) begin
            i2c0_scl_in = LTPI_I2C_SCL[4];
            i2c0_sda_in = LTPI_I2C_SDA[4];
        end else if (i2c_mux_sel == 5) begin
            i2c0_scl_in = DC_SCM_I2C_I3C12_SCL;
            i2c0_sda_in = DC_SCM_I2C_I3C12_SDA;
        end else begin
            i2c0_scl_in = 1'bz;
            i2c0_sda_in = 1'bz;
        end
    end
    // Hold RESET_N inactive.
    assign RESET_N = 1'b1;

    wire [7:0] pc_port80_out;
    wire pltrst_n;
    wire host_rst_warn;

    wire irq_evt_valid;
    wire irq_evt_index;
    wire [7:0] irq_evt_data;
    wire irq_evt_ready;
    wire irq_evt_hold;
    wire irq_evt_resync;
    wire [8:0] irq_evt_lost;

    wire [15:0] host_adapter_address;
    wire host_adapter_read;
    wire host_adapter_write;
    wire [31:0] host_adapter_writedata;
    wire [31:0] host_adapter_readdata;
    wire host_adapter_waitrequest;
    wire host_adapter_readdatavalid;

    wire BIOS_UART_ESPI_TO_HPS;
    wire BIOS_UART_HPS_TO_ESPI;

    wire [3:0] espi_data_in = {DC_SCM_ESPI_IO3, DC_SCM_ESPI_IO2, DC_SCM_ESPI_IO1, DC_SCM_ESPI_IO0};
    wire [3:0] espi_data_out;
    wire [3:0] espi_data_oe;
    wire espi_alert_out;
    wire espi_alert_oe;

    assign DC_SCM_ESPI_IO0 = espi_data_oe[0] ? espi_data_out[0] : 1'bz;
    assign DC_SCM_ESPI_IO1 = espi_data_oe[1] ? espi_data_out[1] : 1'bz;
    assign DC_SCM_ESPI_IO2 = espi_data_oe[2] ? espi_data_out[2] : 1'bz;
    assign DC_SCM_ESPI_IO3 = espi_data_oe[3] ? espi_data_out[3] : 1'bz;
    assign DC_SCM_ESPI_ALERT0_N = (espi_alert_oe && !espi_alert_out) ? 1'b0 : 1'bz;

    host_io_sys u_host_io_sys (
        .clk_clk(sys_clk_100),
        .reset_reset(!sys_clk_100_reset_n),
        .adapter_csr_address(9'b0),
        .adapter_csr_read(1'b0),
        .adapter_csr_write(1'b0),
        .adapter_csr_writedata(32'b0),
        .adapter_csr_byteenable(4'b0),
        .adapter_csr_waitrequest(),
        .adapter_csr_readdata(),
        .adapter_csr_readdatavalid(),
        .irq_mapper_csr_address(10'b0),
        .irq_mapper_csr_read(1'b0),
        .irq_mapper_csr_write(1'b0),
        .irq_mapper_csr_writedata(32'b0),
        .irq_mapper_csr_byteenable(4'b0),
        .irq_mapper_csr_waitrequest(),
        .irq_mapper_csr_readdata(),
        .irq_mapper_csr_readdatavalid(),
        .kcs_csr_address(9'b0),
        .kcs_csr_read(1'b0),
        .kcs_csr_write(1'b0),
        .kcs_csr_writedata(32'b0),
        .kcs_csr_byteenable(4'b0),
        .kcs_csr_waitrequest(),
        .kcs_csr_readdata(),
        .kcs_csr_readdatavalid(),
        .kcs_irq_irq(),
        .mbox_csr_address(9'b0),
        .mbox_csr_read(1'b0),
        .mbox_csr_write(1'b0),
        .mbox_csr_writedata(32'b0),
        .mbox_csr_byteenable(4'b0),
        .mbox_csr_waitrequest(),
        .mbox_csr_readdata(),
        .mbox_csr_readdatavalid(),
        .mbox_irq_irq(),
        .sio_csr_address(9'b0),
        .sio_csr_read(1'b0),
        .sio_csr_write(1'b0),
        .sio_csr_writedata(32'b0),
        .sio_csr_byteenable(4'b0),
        .sio_csr_waitrequest(),
        .sio_csr_readdata(),
        .sio_csr_readdatavalid(),
        .sio_irq_irq(),
        .snoop_csr_address(9'b0),
        .snoop_csr_read(1'b0),
        .snoop_csr_write(1'b0),
        .snoop_csr_writedata(32'b0),
        .snoop_csr_byteenable(4'b0),
        .snoop_csr_waitrequest(),
        .snoop_csr_readdata(),
        .snoop_csr_readdatavalid(),
        .snoop_irq_irq(),
        .com1_serial_sin(BIOS_UART_HPS_TO_ESPI),
        .com1_serial_sout(BIOS_UART_ESPI_TO_HPS),
        .com1_serial_sout_oe(),
        .com1_modem_cts_n(1'b1),
        .com1_modem_rts_n(),
        .com1_modem_dsr_n(1'b1),
        .com1_modem_dcd_n(1'b1),
        .com1_modem_ri_n(1'b1),
        .com1_modem_dtr_n(),
        .com1_modem_out1_n(),
        .com1_modem_out2_n(),
        // TODO: COM2 and its modem signals have no identified board connection.
        .com2_serial_sin(1'b1),
        .com2_serial_sout(),
        .com2_serial_sout_oe(),
        .com2_modem_cts_n(1'b1),
        .com2_modem_rts_n(),
        .com2_modem_dsr_n(1'b1),
        .com2_modem_dcd_n(1'b1),
        .com2_modem_ri_n(1'b1),
        .com2_modem_dtr_n(),
        .com2_modem_out1_n(),
        .com2_modem_out2_n(),
        // TODO: external IRQ, vGPIO, and debug/status connections are not mapped.
        .irq_ext_irq(8'b0),
        .post_post0_code(pc_port80_out),
        .post_post0_strobe(),
        .post_post1_code(),
        .post_post1_strobe(),
        .dbg_host_io_adapter_0_dbg_bus(),
        .dbg_host_io_adapter_0_dbg_trig(),
        .dbg_kcs_mailbox_0_dbg_bus(),
        .dbg_kcs_mailbox_0_dbg_trig(),
        .dbg_sio_config_0_dbg_bus(),
        .dbg_sio_config_0_dbg_trig(),
        .dbg_lpc_snoop_0_dbg_bus(),
        .dbg_lpc_snoop_0_dbg_trig(),
        .dbg_sio_mailbox_0_dbg_bus(),
        .dbg_sio_mailbox_0_dbg_trig(),
        .sio_pltrst_pltrst_n(pltrst_n),
        .dbg_irq_mapper_0_dbg_bus(),
        .dbg_irq_mapper_0_dbg_trig(),
        .irq_evt_irq_evt_valid          (irq_evt_valid),          //  output,    width = 1,               irq_evt.irq_evt_valid
        .irq_evt_irq_evt_index          (irq_evt_index),          //  output,    width = 1,                      .irq_evt_index
        .irq_evt_irq_evt_data           (irq_evt_data),           //  output,    width = 8,                      .irq_evt_data
        .irq_evt_irq_evt_ready          (irq_evt_ready),          //   input,    width = 1,                      .irq_evt_ready
        .irq_evt_irq_evt_hold           (irq_evt_hold),           //   input,    width = 1,                      .irq_evt_hold
        .irq_evt_irq_evt_resync         (irq_evt_resync),         //   input,    width = 1,                      .irq_evt_resync
        .irq_evt_irq_evt_lost           (irq_evt_lost),           //   input,    width = 9,                      .irq_evt_lost
        .host_adapter_address           (host_adapter_address),           //   input,   width = 16,          host_adapter.address
        .host_adapter_read(host_adapter_read),  //   input,    width = 1,                      .read
        .host_adapter_write             (host_adapter_write),             //   input,    width = 1,                      .write
        .host_adapter_writedata         (host_adapter_writedata),         //   input,   width = 32,                      .writedata
        .host_adapter_readdata          (host_adapter_readdata),          //  output,   width = 32,                      .readdata
        .host_adapter_waitrequest       (host_adapter_waitrequest),       //  output,    width = 1,                      .waitrequest
        .host_adapter_readdatavalid(host_adapter_readdatavalid)  //  output,    width = 1,
    );

    avenue_city_ltpi_gpio_control u_hpm_stby (
        .clk_i           (ref_clk_25m),
        .reset_n_i       (sys_clk_100_reset_n),
        .hpm_stby_rdy_i  (DC_SCM_STBY_RDY),
        .scm_aux_pg_i    (ltpi_init_done),
        .hpm_stby_en_o   (DC_SCM_STBY_EN),
        .hpm_stby_rst_n_o(DC_SCM_STBY_RST),
        .bmc_pwr_btn_i   (ltpi_pio_outputs[1]),
        .bmc_rst_btn_i   (ltpi_pio_outputs[2]),
        .host_ps_pwrok_o (ltpi_pio_inputs[28]),
        .host_s0_pwrok_o (ltpi_pio_inputs[29]),
        .fp_pwr_btn_n_o  (ltpi_pio_inputs[30]),
        .fp_rst_btn_n_o  (ltpi_pio_inputs[31]),
        .port80_data_i   (pc_port80_out),
        .gpio_i          (ltpi_gpio_o),
        .gpio_o          (ltpi_gpio_i)
    );

    // RGMII TX clock DDR GPIO
    wire rgmii_tx_clk;
    ddr_gpio ddr_gpio_inst (
        .ck     (rgmii_tx_clk),
        .din    (2'b01),
        .pad_out(GBE_TX_CLK)
    );

    // Baseline-A55 system top module
    baseline_top u_baseline_top (
        // External FPGA reset
        .fpga_reset_n_reset_n(fpga_reset_n),
        // System clock and reset to FPGA
        .system_clk_clk(sys_clk_100),
        .system_reset_n_reset_n(sys_clk_100_reset_n),
        // External RGMII PHY interface
        .phy_rgmii_rgmii_rx_clk(GBE_RX_CLK),
        .phy_rgmii_rgmii_rxd(gbe_rgmii_rxd),
        .phy_rgmii_rgmii_rx_ctl(GBE_RX_CTL),
        .phy_rgmii_rgmii_tx_clk(rgmii_tx_clk),
        .phy_rgmii_rgmii_txd(gbe_rgmii_txd),
        .phy_rgmii_rgmii_tx_ctl(GBE_TX_CTL),
        //
        // HPS Clock
        .hps_io_hps_osc_clk(hps_osc_clk),
        // HPS EMIF interface
        .emif_hps_emif_mem_ck_0_mem_ck_t(emif_hps_emif_mem_0_mem_ck_t),
        .emif_hps_emif_mem_ck_0_mem_ck_c(emif_hps_emif_mem_0_mem_ck_c),
        .emif_hps_emif_mem_0_mem_cke(emif_hps_emif_mem_0_mem_cke),
        .emif_hps_emif_mem_reset_n_mem_reset_n(emif_hps_emif_mem_0_mem_reset_n),
        .emif_hps_emif_mem_0_mem_dqs_t(emif_hps_emif_mem_0_mem_dqs_t),
        .emif_hps_emif_mem_0_mem_dqs_c(emif_hps_emif_mem_0_mem_dqs_c),
        .emif_hps_emif_mem_0_mem_dq(emif_hps_emif_mem_0_mem_dq),
        .emif_hps_emif_oct_0_oct_rzqin(emif_hps_emif_oct_0_oct_rzqin),
        .emif_hps_emif_ref_clk_0_clk(emif_hps_emif_ref_clk_0_clk),
        .emif_hps_emif_mem_0_mem_cs(emif_hps_emif_mem_0_mem_cs),
        .emif_hps_emif_mem_0_mem_ca(emif_hps_emif_mem_0_mem_ca),
        .emif_hps_emif_mem_0_mem_dmi(emif_hps_emif_mem_0_mem_dmi),
        // HPS Peripherals
        .hps_io_sdmmc_cclk(hps_sdmmc_CCLK),
        .hps_io_sdmmc_cmd(hps_sdmmc_CMD),
        .hps_io_sdmmc_data0(hps_sdmmc_D0),
        .hps_io_sdmmc_data1(hps_sdmmc_D1),
        .hps_io_sdmmc_data2(hps_sdmmc_D2),
        .hps_io_sdmmc_data3(hps_sdmmc_D3),
        .hps_io_i2c1_sda(hps_i2c0_SDA),
        .hps_io_i2c1_scl(hps_i2c0_SCL),
        .hps_io_i3c0_sda(hps_i3c0_SDA),
        .hps_io_i3c0_scl(hps_i3c0_SCL),
        .hps_io_uart1_rx(hps_uart0_RX),
        .hps_io_uart1_tx(hps_uart0_TX),
        .hps_io_usb1_clk(hps_usb1_CLK),
        .hps_io_usb1_stp(hps_usb1_STP),
        .hps_io_usb1_dir(hps_usb1_DIR),
        .hps_io_usb1_nxt(hps_usb1_NXT),
        .hps_io_usb1_data0(hps_usb1_DATA0),
        .hps_io_usb1_data1(hps_usb1_DATA1),
        .hps_io_usb1_data2(hps_usb1_DATA2),
        .hps_io_usb1_data3(hps_usb1_DATA3),
        .hps_io_usb1_data4(hps_usb1_DATA4),
        .hps_io_usb1_data5(hps_usb1_DATA5),
        .hps_io_usb1_data6(hps_usb1_DATA6),
        .hps_io_usb1_data7(hps_usb1_DATA7),
        .hps_io_gpio3(o_usb1_ulpi_reset_n),
        .hps_io_gpio28(SDCARD_PRSNT),
        .hps_io_gpio44(ETH1_RESETn),
        .hps_io_gpio47(FAN_EN),
        // HPS USB1 (3.1) interface (not used, tied off or left unconnected in this baseline design)
        .usb31_io_vbus_det(1'b0),
        .usb31_io_flt_bar(1'b0),
        .usb31_io_usb_ctrl(),
        .usb31_io_usb31_id(1'b0),
        .usb31_phy_refclk_p_clk(1'b0),
        .usb31_phy_rx_serial_n_i_rx_serial_n(1'b0),
        .usb31_phy_rx_serial_p_i_rx_serial_p(1'b0),
        .usb31_phy_pma_cpu_clk_clk(1'b0),
        .usb31_phy_reconfig_rst_reset(1'b0),
        .usb31_phy_reconfig_clk_clk(1'b0),
        .usb31_phy_reconfig_slave_address(21'b0),
        .usb31_phy_reconfig_slave_byteenable(4'b0),
        .usb31_phy_reconfig_slave_readdatavalid(),
        .usb31_phy_reconfig_slave_read(1'b0),
        .usb31_phy_reconfig_slave_write(1'b0),
        .usb31_phy_reconfig_slave_readdata(),
        .usb31_phy_reconfig_slave_writedata(32'b0),
        .usb31_phy_reconfig_slave_waitrequest(),
        //
        // Interrupts
        .f2h_interrupts_irq(fpga2hps_interrupts),
        // NiosV subsys PIO
        .niosv_pio_in_export(niosv_pio_in),
        .niosv_pio_out_export(),
        // EMAC1 MDIO signals
        .u_shell_subsys_u_hps_subsys_u_agilex_hps_emac1_mdio_mac_mdc(emac1_mdc),
        .u_shell_subsys_u_hps_subsys_u_agilex_hps_emac1_mdio_mac_mdi(emac1_mdi),
        .u_shell_subsys_u_hps_subsys_u_agilex_hps_emac1_mdio_mac_mdo(emac1_mdo),
        .u_shell_subsys_u_hps_subsys_u_agilex_hps_emac1_mdio_mac_mdoe(emac1_mdoe),
        .hps_usrclk1_25m_clk                                                  (ref_clk_25m),                                                  //  output,    width = 1,                                              hps_usrclk1_25m.clk
        .u_fabric_subsys_ltpi_0_refclk_25mhz_clk                              (ref_clk_25m),                              //   input,    width = 1,                          u_fabric_subsys_ltpi_0_refclk_25mhz.clk
        .hps_input_pio_export                                                 (ltpi_pio_inputs),                                                 //   input,   width = 32,                                                hps_input_pio.export
        .hps_output_pio_export                                                (ltpi_pio_outputs),                                                //  output,   width = 32,                                               hps_output_pio.export
        .u_fabric_subsys_ltpi_0_channels_ll_gpio_in(16'b0),
        .u_fabric_subsys_ltpi_0_channels_ll_gpio_out(),
        .u_fabric_subsys_ltpi_0_channels_nl_gpio_in(ltpi_gpio_i),
        .u_fabric_subsys_ltpi_0_channels_nl_gpio_out(ltpi_gpio_o),
        .u_fabric_subsys_ltpi_0_channels_smb_scl(LTPI_I2C_SCL),
        .u_fabric_subsys_ltpi_0_channels_smb_sda(LTPI_I2C_SDA),
        .u_fabric_subsys_ltpi_0_error_signals_link_config_timeout_err(ltpi_err[0]),
        .u_fabric_subsys_ltpi_0_error_signals_link_speed_timeout_err(ltpi_err[1]),
        .u_fabric_subsys_ltpi_0_error_signals_unknown_comma_err(ltpi_err[2]),
        .u_fabric_subsys_ltpi_0_error_signals_crc_err(ltpi_err[3]),
        .u_fabric_subsys_ltpi_0_error_signals_link_lost_err(ltpi_err[4]),
        .u_fabric_subsys_ltpi_0_status_signals_link_aligned(ltpi_link_aligned),
        .u_fabric_subsys_ltpi_0_status_signals_local_link_state(ltpi_local_link_state),
        .u_fabric_subsys_ltpi_0_status_signals_nl_gpio_stable(ltpi_nl_gpio_stable),
        .u_fabric_subsys_ltpi_0_status_signals_ltpi_pll_locked(ltpi_pll_locked),
        .u_fabric_subsys_ltpi_0_lvds_tx_data_lvds_tx(LTPI_TX_DATA),
        .u_fabric_subsys_ltpi_0_lvds_tx_data_n_lvds_tx(LTPI_TX_DATA_N),
        .u_fabric_subsys_ltpi_0_lvds_tx_clk_lvds_tx(LTPI_TX_CLK),
        .u_fabric_subsys_ltpi_0_lvds_tx_clk_n_lvds_tx(LTPI_TX_CLK_N),
        .u_fabric_subsys_ltpi_0_lvds_rx_data_lvds_rx(LTPI_RX_DATA),
        .u_fabric_subsys_ltpi_0_lvds_rx_data_n_lvds_rx(LTPI_RX_DATA_N),
        .u_fabric_subsys_ltpi_0_lvds_rx_clk_lvds_rx(LTPI_RX_CLK),
        .u_fabric_subsys_ltpi_0_lvds_rx_clk_n_lvds_rx(LTPI_RX_CLK_N),
        .hps_i2c0_scl_i_clk                                                   (i2c0_scl_in),                                                   //   input,    width = 1,                                               hps_i2c0_scl_i.clk
        .hps_i2c0_scl_oe_clk                                                  (i2c0_scl_oe),                                                  //  output,    width = 1,                                              hps_i2c0_scl_oe.clk
        .hps_i2c0_sda_i                                                       (i2c0_sda_in),                                                       //   input,    width = 1,                                                     hps_i2c0.sda_i
        .hps_i2c0_sda_oe                                                      (i2c0_sda_oe),                                                      //  output,    width = 1,                                                             .sda_oe
        // The legacy HPS eSPI CSR bridge has no connected master.
        .mm_bridge_0_m0_readdata(32'b0),
        .mm_bridge_0_m0_writedata(),
        .mm_bridge_0_m0_address(),
        .mm_bridge_0_m0_write(),
        .mm_bridge_0_m0_read(),
        .espi_uart0_tx(BIOS_UART_HPS_TO_ESPI),
        .espi_uart0_rx(BIOS_UART_ESPI_TO_HPS),
        .espi_uart0_cts_n(1'b0),
        .espi_uart0_dsr_n(1'b0),
        .espi_uart0_dcd_n(1'b0),
        .espi_uart0_ri_n(1'b1),
        .espi_conduit_espi_alert_n_o      (espi_alert_out),                                          //  output,    width = 1,                                                 espi_conduit.espi_alert_n_o
        .espi_conduit_espi_alert_n_oe     (espi_alert_oe),                                         //  output,    width = 1,                                                             .espi_alert_n_oe
        .espi_conduit_espi_clk            (DC_SCM_ESPI_SCK),                                                //   input,    width = 1,                                                             .espi_clk
        .espi_conduit_espi_cs_n           (DC_SCM_ESPI_CS0_N),                                               //   input,    width = 1,                                                             .espi_cs_n
        .espi_conduit_espi_data_i         (espi_data_in),                                             //   input,    width = 4,                                                             .espi_data_i
        .espi_conduit_espi_data_o         (espi_data_out),                                             //  output,    width = 4,                                                             .espi_data_o
        .espi_conduit_espi_data_oe        (espi_data_oe),                                            //  output,    width = 4,                                                             .espi_data_oe
        .espi_conduit_espi_reset_n        (DC_SCM_ESPI_RESET_N),                                            //   input,    width = 1,                                                             .espi_reset_n

        .vw_conduit_ec_to_pch                                                 (8'b0),                                                 //   input,    width = 8,                                                   vw_conduit.ec_to_pch
        .vw_conduit_host_c10                                                  (),                                                  //  output,    width = 1,                                                             .host_c10
        .vw_conduit_pltrst_n                                                  (pltrst_n),                                                  //  output,    width = 1,                                                             .pltrst_n
        .vw_conduit_host_rst_ack                                              (host_rst_warn),                                              //   input,    width = 1,                                                             .host_rst_ack
        .vw_conduit_host_rst_warn                                             (host_rst_warn),                                             //  output,    width = 1,                                                             .host_rst_warn
        .vw_conduit_nmiout_n                                                  (),                                                  //  output,    width = 1,                                                             .nmiout_n
        .vw_conduit_oob_rst_ack                                               (1'b0),                                               //   input,    width = 1,                                                             .oob_rst_ack
        .vw_conduit_oob_rst_warn                                              (),                                              //  output,    width = 1,                                                             .oob_rst_warn
        .vw_conduit_pch_to_ec                                                 (),                                                 //  output,    width = 8,                                                             .pch_to_ec
        .vw_conduit_pme_n                                                     (1'b1),                                                     //   input,    width = 1,                                                             .pme_n
        .vw_conduit_rcin_n                                                    (1'b1),                                                    //   input,    width = 1,                                                             .rcin_n
        .vw_conduit_rsmrst_n                                                  (sys_clk_100_reset_n),                                                  //   input,    width = 1,                                                             .rsmrst_n
        .vw_conduit_sci_n                                                     (1'b1),                                                     //   input,    width = 1,                                                             .sci_n
        .vw_conduit_slave_boot_load_done                                      (sys_clk_100_reset_n),                                      //   input,    width = 1,                                                             .slave_boot_load_done
        .vw_conduit_slave_boot_load_status                                    (sys_clk_100_reset_n),                                    //   input,    width = 1,                                                             .slave_boot_load_status
        .vw_conduit_error_fatal                                               (1'b0),                                               //   input,    width = 1,                                                             .error_fatal
        .vw_conduit_error_nonfatal                                            (1'b0),                                            //   input,    width = 1,                                                             .error_nonfatal
        .vw_conduit_slp_a_n                                                   (),                                                   //  output,    width = 1,                                                             .slp_a_n
        .vw_conduit_slp_lan_n                                                 (),                                                 //  output,    width = 1,                                                             .slp_lan_n
        .vw_conduit_slp_s3_n                                                  (),                                                  //  output,    width = 1,                                                             .slp_s3_n
        .vw_conduit_slp_s4_n                                                  (),                                                  //  output,    width = 1,                                                             .slp_s4_n
        .vw_conduit_slp_s5_n                                                  (),                                                  //  output,    width = 1,                                                             .slp_s5_n
        .vw_conduit_slp_wlan_n                                                (),                                                //  output,    width = 1,                                                             .slp_wlan_n
        .vw_conduit_smi_n                                                     (1'b1),                                                     //   input,    width = 1,                                                             .smi_n
        .vw_conduit_smiout_n                                                  (),                                                  //  output,    width = 1,                                                             .smiout_n
        .vw_conduit_sus_ack_n                                                 (1'b0),                                                 //   input,    width = 1,                                                             .sus_ack_n
        .vw_conduit_sus_pwrdn_ack                                             (),                                             //  output,    width = 1,                                                             .sus_pwrdn_ack
        .vw_conduit_sus_stat_n                                                (),                                                //  output,    width = 1,                                                             .sus_stat_n
        .vw_conduit_sus_warn_n                                                (),                                                //  output,    width = 1,                                                             .sus_warn_n
        .vw_conduit_wake_n                                                    (1'b1),                                                    //   input,    width = 1,                                                             .wake_n

        .irq_evt_irq_evt_valid                                                (irq_evt_valid),                                                //   input,    width = 1,                                                      irq_evt.irq_evt_valid
        .irq_evt_irq_evt_index                                                (irq_evt_index),                                                //   input,    width = 1,                                                             .irq_evt_index
        .irq_evt_irq_evt_data                                                 (irq_evt_data),                                                 //   input,    width = 8,                                                             .irq_evt_data
        .irq_evt_irq_evt_ready                                                (irq_evt_ready),                                                //  output,    width = 1,                                                             .irq_evt_ready
        .irq_evt_irq_evt_hold                                                 (irq_evt_hold),                                                 //  output,    width = 1,                                                             .irq_evt_hold
        .irq_evt_irq_evt_resync                                               (irq_evt_resync),                                               //  output,    width = 1,                                                             .irq_evt_resync
        .irq_evt_irq_evt_lost                                                 (irq_evt_lost),                                                //  output,    width = 9,                                                             .irq_evt_lost

        .host_adapter_address                                                 (host_adapter_address),                                                 //  output,   width = 16,                                                 host_adapter.address
        .host_adapter_read                                                    (host_adapter_read),                                                    //  output,    width = 1,                                                             .read
        .host_adapter_write                                                   (host_adapter_write),                                                   //  output,    width = 1,                                                             .write
        .host_adapter_writedata                                               (host_adapter_writedata),                                               //  output,   width = 32,                                                             .writedata
        .host_adapter_readdata                                                (host_adapter_readdata),                                                //   input,   width = 32,                                                             .readdata
        .host_adapter_waitrequest                                             (host_adapter_waitrequest),                                             //   input,    width = 1,                                                             .waitrequest
        .host_adapter_readdatavalid                                           (host_adapter_readdatavalid),                                           //   input,    width = 1,                                                             .readdatavalid
        .vgpio_gpio_in(128'b0),
        .vgpio_gpio_out(),
        .dbg_vw_gpio_0_dbg_bus(),
        .dbg_vw_gpio_0_dbg_trig()

    );

endmodule
