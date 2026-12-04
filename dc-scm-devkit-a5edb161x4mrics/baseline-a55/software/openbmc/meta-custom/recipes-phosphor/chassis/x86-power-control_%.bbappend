FILESEXTRAPATHS:prepend := "${THISDIR}/${PN}:"

SRC_URI += "file://power-config-host0.json file://fabric-ready.conf"

do_install:append() {
    install -d ${D}${datadir}/${PN}
    install -m 0644 ${UNPACKDIR}/power-config-host0.json ${D}${datadir}/${PN}/
    install -d ${D}${systemd_system_unitdir}/xyz.openbmc_project.Chassis.Control.Power@.service.d
    install -m 0644 ${UNPACKDIR}/fabric-ready.conf \
        ${D}${systemd_system_unitdir}/xyz.openbmc_project.Chassis.Control.Power@.service.d/
}

FILES:${PN} += "${systemd_system_unitdir}/xyz.openbmc_project.Chassis.Control.Power@.service.d"
