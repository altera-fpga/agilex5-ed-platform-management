SUMMARY = "OpenBMC package groups for Agilex 5E HPS BMC"
DESCRIPTION = "Satisfies virtual-obmc-* providers required by obmc-phosphor-image. \
Phase 0: stubs only — no hardware-specific software yet. \
Phase 1+ will add fan control, sensor management, host control, and IPMI OEM extensions here."
PR = "r1"

inherit packagegroup
inherit obmc-phosphor-utils

PROVIDES = "${PACKAGES}"
PACKAGES = " \
    ${PN}-chassis \
    ${PN}-flash \
    ${PN}-system \
    ${PN}-fans \
    "

PROVIDES += "virtual/obmc-chassis-mgmt"
PROVIDES += "virtual/obmc-flash-mgmt"
PROVIDES += "virtual/obmc-system-mgmt"
PROVIDES += "virtual/obmc-fan-mgmt"

RPROVIDES:${PN}-chassis += "virtual-obmc-chassis-mgmt"
RPROVIDES:${PN}-flash   += "virtual-obmc-flash-mgmt"
RPROVIDES:${PN}-system  += "virtual-obmc-system-mgmt"
RPROVIDES:${PN}-fans    += "virtual-obmc-fan-mgmt"

SUMMARY:${PN}-chassis = "Agilex 5E Chassis management (Phase 0 stub)"
RDEPENDS:${PN}-chassis = ""

SUMMARY:${PN}-flash = "Agilex 5E Flash management (Phase 0 stub)"
RDEPENDS:${PN}-flash = ""

SUMMARY:${PN}-system = "Agilex 5E System management"
RDEPENDS:${PN}-system = " \
    dbus-broker-config \
    first-boot-set-priv \
    phase0-masks \
    network-config \
    ipmitool \
    curl \
    i2c-tools \
    iperf3 \
    "

# DC-SCM carrier: only the on-carrier temperature sensor is exposed, matching
# the Antmicro reference (single "DC SCM Breakout Board" entry on the webui
# Sensors page). This is done with stock phosphor-hwmon reading the TI TMP75 at
# 0x48 on HPS I3C1 (see meta-altera-openbmc phosphor-hwmon_%.bbappend +
# tmp75@48.conf) plus a chassis inventory association.
#
# The SM43 sensor-board demo stack is intentionally NOT used on the DC-SCM
# carrier: entity-manager, entity-config, dbus-sensors, kernel-module-axi-fan-
# control, phosphor-pid-control, sdm-pwm-demo, fan-pwm-manual, iis2dulpx-accel,
# qtpy-uart-bridge, p3t1755-temp-bridge, tsc1641-current-bridge. Those userspace
# recipes (and the dbus-sensors patches) were deleted from this tree to match the
# Antmicro reference; only the kernel-side driver configs remain.
SUMMARY:${PN}-fans = "Agilex 5E Fan management (DC-SCM: none)"
RDEPENDS:${PN}-fans = " \
    phosphor-hwmon \
    phosphor-inventory-manager-chassis \
    "
