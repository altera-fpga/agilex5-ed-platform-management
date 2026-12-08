# ATF selects its console UART at build time via SOCFPGA_UART_CONFIG:
#   0 -> PLAT_UART0_BASE, 1 -> PLAT_UART1_BASE
#   (plat/altera/soc/common/include/platform_def.h; agilex3 has the same knob).
# Each machine declares its console UART; forward it into the ATF make so BL31
# prints on the wired console. Without this, BL31 comes up on UART0 and a
# UART1-console board (e.g. the DC-SCM carrier) appears to hang right after the
# SPL->ATF handoff.
#
# Shared-layer safe: this is machine-agnostic and falls back to "0" (ATF's own
# default, = UART0) for any machine that does not set it — so the SM43 devkit
# (agilex5e_013b_openbmc) and the Agilex3 devkit (agilex3_openbmc) are
# unaffected, while agilex5e_dcscm_openbmc sets it to "1".
SOCFPGA_UART_CONFIG ??= "0"
EXTRA_OEMAKE:append = " SOCFPGA_UART_CONFIG=${SOCFPGA_UART_CONFIG}"
