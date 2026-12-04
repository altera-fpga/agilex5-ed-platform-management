SUMMARY = "Manage LTPI I2C reprobe and MAX6621 rebind services"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://ltpi-i2c-probe file://ltpi-i2c-probe.service \
           file://max6621-rebind file://max6621-rebind.service"
S = "${UNPACKDIR}"

inherit systemd

SYSTEMD_SERVICE:${PN} = "ltpi-i2c-probe.service max6621-rebind.service"
SYSTEMD_AUTO_ENABLE:${PN} = "enable"

do_install() {
    install -d ${D}${sbindir} ${D}${systemd_system_unitdir}
    for f in ltpi-i2c-probe max6621-rebind; do
        install -m 0755 ${S}/$f ${D}${sbindir}/$f
        sed 's|@SBINDIR@|${sbindir}|g' ${S}/$f.service > ${D}${systemd_system_unitdir}/$f.service
        chmod 0644 ${D}${systemd_system_unitdir}/$f.service
    done
}
