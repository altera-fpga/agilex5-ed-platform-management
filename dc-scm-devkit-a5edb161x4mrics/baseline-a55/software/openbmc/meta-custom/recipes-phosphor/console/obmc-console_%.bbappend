FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

# Host console on HPS UART0 (FPGA pins BP80/BP81), used for SOL
OBMC_CONSOLE_HOST_TTY = "ttyS1"

PACKAGECONFIG:remove = "udev"
SRC_URI:remove = "file://${BPN}.conf"

SRC_URI += "file://server.ttyS1.conf file://90-obmc-console-host.rules"

do_install:append() {
    install -d ${D}${nonarch_base_libdir}/udev/rules.d
    install -m 0644 ${UNPACKDIR}/90-obmc-console-host.rules ${D}${nonarch_base_libdir}/udev/rules.d/
}

FILES:${PN} += "${nonarch_base_libdir}/udev/rules.d/90-obmc-console-host.rules"
