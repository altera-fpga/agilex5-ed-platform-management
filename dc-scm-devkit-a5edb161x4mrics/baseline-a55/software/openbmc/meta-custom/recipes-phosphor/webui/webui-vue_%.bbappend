FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

# SOL console renders broken with xterm.js v6 under bmcweb's CSP; fixed
# upstream after the revision meta-phosphor pins.
SRC_URI += "file://0001-downgrade-xterm-to-v4-for-bmcweb-csp-compatibility.patch"

# Refresh sensor readings every 2 s
SRC_URI += "file://0002-sensors-refresh-readings-every-2-s.patch"

# SOL console fills the window height
SRC_URI += "file://0003-sol-fit-console-height-to-the-window.patch"

# Sensors refresh without clearing the table
SRC_URI += "file://0004-sensors-refresh-without-clearing-the-table.patch"

# SOL console survives leaving the page
SRC_URI += "file://0005-sol-keep-the-console-when-leaving-the-page.patch"
