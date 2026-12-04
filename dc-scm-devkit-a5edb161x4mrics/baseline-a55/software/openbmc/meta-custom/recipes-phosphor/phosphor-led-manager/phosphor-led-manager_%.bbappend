# phosphor-led-manager post-install fix for wrynose
#
# phosphor-led-manager's pkg_postinst returns 1 to request first-boot deferral,
# which is no longer supported in wrynose (Yocto 6.0). Replace with an empty
# build-time postinst and defer actual systemctl work to pkg_postinst_ontarget.

pkg_postinst:${PN} () {
#!/bin/sh
exit 0
}

pkg_postinst_ontarget:${PN} () {
#!/bin/sh
if type systemctl >/dev/null 2>&1; then
    systemctl daemon-reload
fi
}
