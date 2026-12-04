FILESEXTRAPATHS:prepend := "${THISDIR}/${PN}:"

# DC-SCM carrier board temperature sensor (TI TMP75 @ 0x48 on HPS I3C1,
# 10da1000). This is the only sensor exposed on the DC-SCM carrier — it maps to
# the single "DC SCM Breakout Board" entry on the Redfish/webui Sensors page,
# matching the Antmicro reference. (The SM43 sensor-board demo peripherals —
# entity-manager/dbus-sensors, AXI fan, accel, QT Py, P3T1755, TSC1641 — are
# intentionally NOT installed on this design.)
SYSTEMD_ENVIRONMENT_FILE:${PN}:append = " \
               obmc/hwmon/soc@0/i3c@10da1000/tmp75@48.conf"
