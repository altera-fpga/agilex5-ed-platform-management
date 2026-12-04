SUMMARY = "U-boot"
DESCRIPTION = "This receipe enables u-boot customizations(device tree, configs and patches)"

# Prepare the path of the device tree file location
UBOOT_DEVICE_TREE_SRC_PATH := "${THISDIR}/files/dts"

# Set path for configs, source patches, and helper SPL overlay
FILESEXTRAPATHS:prepend := "${THISDIR}/files/configs:${THISDIR}/files/patches:${THISDIR}/files/dts:"

# Helper-only SPL device-tree overlay (QSPI flash0 first @ 0x00A00000)
SRC_URI:append = " file://qspi_helper_spl.dtsi "

# Conditionally disable FAT environment for QSPI-only boot
SRC_URI += "${@bb.utils.contains('SSBL_BOOT_SRC', 'qspi', 'file://disable-fat-env.cfg', '', d)}"

# Enable LZMA kernel decompression (not enabled by default in CL/Altera mitysom defconfig)
SRC_URI:append = " file://enable_lzma.cfg "

# Enable the XGMAC MAC driver for Agilex5. The CL 0005 ethernet patch enables
# the KSZ9131 PHY + MDIO + gmac1 DT node but not the MAC driver itself, so
# U-Boot reports "No ethernet found". The Agilex5 HPS MAC is an XGMAC
# (compatible "intel,socfpga-dwxgmac"); ETH_DESIGNWARE only matches
# "altr,socfpga-stmmac" and will not bind. This fragment enables
# DWC_ETH_XGMAC_SOCFPGA (auto-selects DWC_ETH_XGMAC + REGMAP + SYSCON).
SRC_URI:append = " file://enable-ethernet.cfg "

# Critical Link MitySOM-A5E Mini board support ported onto altera-fpga socfpga_v2026.04.
# Patches extracted from git.criticallink.com/git/u-boot-socfpga.git socfpga_v2026.04
# (base commit e09d6fcc95f — the Altera 26.1.1 release tag). Original CL authorship retained.
SRC_URI:append = " \
    file://0001-ddr-altera-agilex5-Print-DDR-frequency.patch \
    file://0002-cl-factoryconfig-Add-Critical-Link-factoryconfig-sup.patch \
    file://0003-mity_a5e-Add-support-for-Critical-Link-Agilex-5-boar.patch \
    file://0004-mity_a5e-Split-the-device-tree-into-one-per-platform.patch \
    file://0005-mity_a5e-Enable-ethernet-with-the-factory-config-MAC.patch \
    file://0006-mity_a5e-Source-boot.scr-directly-from-bootcmd-so-a-.patch \
    file://0007-mity_a5e-Trim-the-default-environment-to-the-variabl.patch \
    file://0008-mity_a5e-Drop-the-ramdisk-bootargs-that-the-boot-scr.patch \
    file://0009-mity_a5e-Enable-the-QSPI-boot-flash-so-it-can-be-ref.patch \
    file://0010-cl-factoryconfig-Drop-the-duplicate-board_-identity-.patch \
    file://0011-reset-socfpga-Only-bind-sysreset-when-that-driver-is.patch \
    file://0012-mity_a5e-Point-bootfile-at-the-kernel-image-the-boot.patch \
    file://0013-mity_a5e-Zero-the-sd-ds-DLL-slave-control-register-s.patch \
    file://0014-mity_a5e-add-SD-provisioning-command.patch \
"

# Board branding fix (ported from Antmicro)
SRC_URI:append = " file://0002-update-model.patch \
"

python () {
    import bb

    dtb = d.getVar("UBOOT_DEVICE_TREE")

    if not dtb:
        bb.fatal("UBOOT_DEVICE_TREE is not set. Please define it (e.g., socfpga_agilex5_socdk.dtb).")

    # Strip .dtb suffix if present
    base = dtb.replace(".dtb", "") if dtb.endswith(".dtb") else dtb

    dtsi_file = f"{d.getVar('S')}/arch/arm/dts/{base}-u-boot.dtsi"
    d.setVar("UBOOT_DTSI_FILE", dtsi_file)
}

# FSBL - based on boot source (SSBL_BOOT_SRC) configuration, update
# the u-boot,spl-boot-order property in device tree source file
do_configure:append() {

    if [ "${SSBL_BOOT_SRC}" = "mmc0" ]; then
        # Replace the value of the u-boot,spl-boot-order property with '&mmc,&flash0,"/memory"'
        sed -i 's/^\(\s*u-boot,spl-boot-order\s*=\s*\).*$/\1\&mmc,\&flash0,"\/memory";/' "${UBOOT_DTSI_FILE}"

    elif [ "${SSBL_BOOT_SRC}" = "qspi" ]; then
        # Replace the value of the u-boot,spl-boot-order property with '&flash0,"/memory"'
        sed -i 's/^\(\s*u-boot,spl-boot-order\s*=\s*\).*$/\1\&flash0,"\/memory";/' "${UBOOT_DTSI_FILE}"

    elif [ "${SSBL_BOOT_SRC}" = "nand" ]; then
        # Replace the value of the u-boot,spl-boot-order property with '&nand,&flash0,"/memory"'
        sed -i 's/^\(\s*u-boot,spl-boot-order\s*=\s*\).*$/\1\&nand,\&flash0,"\/memory";/' "${UBOOT_DTSI_FILE}"
    else
        :
    fi

    # DC-SCM carrier ethernet: EMAC1 reaches the KSZ9131 through the fabric
    # GMII-to-RGMII converter, so the MAC must be in GMII mode (otherwise the
    # driver falls back to phy-mode "rgmii", selects the HPS RGMII pins and no
    # frames reach the converter). Skews match the Linux baseline_a55.dts.
    if ! grep -q 'dcscm-gmac1-override' "${UBOOT_DTSI_FILE}"; then
        cat >> "${UBOOT_DTSI_FILE}" <<'EOF'

/* dcscm-gmac1-override */
&gmac1 {
	mac-mode = "gmii";
	max-speed = <1000>;
};

&emac1_phy0 {
	/delete-property/ txd0-skew-psec;
	/delete-property/ txd1-skew-psec;
	/delete-property/ txd2-skew-psec;
	/delete-property/ txd3-skew-psec;
	/delete-property/ txen-skew-psec;
	/delete-property/ rxd0-skew-psec;
	/delete-property/ rxd1-skew-psec;
	/delete-property/ rxd2-skew-psec;
	/delete-property/ rxd3-skew-psec;
	/delete-property/ rxdv-skew-psec;
	txc-skew-psec = <1700>;
	rxc-skew-psec = <1600>;
};
EOF
    fi
}

# Rebuild SPL with the QSPI helper overlay in a separate output directory so
# the SD mmc0 u-boot-spl-dtb.hex / u-boot.itb stay unchanged.
do_compile:append() {
	helper_overlay="${UNPACKDIR}/qspi_helper_spl.dtsi"
	if [ ! -f "${helper_overlay}" ]; then
		bbfatal "Missing helper SPL overlay: ${helper_overlay}"
	fi

	# Match u-boot.inc: builddir = "${config}-${type}"
	config_dir="${B}/${UBOOT_DEFCONFIG}-${UBOOT_CONFIG}"
	if [ ! -d "${config_dir}" ]; then
		config_dir=$(ls -d ${B}/*${UBOOT_DEFCONFIG}* 2>/dev/null | grep -v '/qspi-helper-spl$' | head -1)
	fi
	if [ -z "${config_dir}" ] || [ ! -d "${config_dir}" ]; then
		bbfatal "U-Boot build directory not found for helper SPL rebuild"
	fi

	if ! grep -q '^CONFIG_SPL_SPI_LOAD=y' "${config_dir}/.config"; then
		bbfatal "CONFIG_SPL_SPI_LOAD is not enabled; cannot build QSPI helper SPL"
	fi

	# Separate output directory (sibling of the SD config build tree).
	helper_dir="${B}/qspi-helper-spl"
	rm -rf "${helper_dir}"
	cp -a "${config_dir}" "${helper_dir}"

	# Overlay applies on top of the shared mity_a5e U-Boot dtsi (included by
	# the platform-specific *-u-boot.dtsi). Edit only for this rebuild.
	dtsi="${S}/arch/arm/dts/socfpga_agilex5_mity_a5e-u-boot.dtsi"
	if [ ! -f "${dtsi}" ]; then
		bbfatal "Missing U-Boot dtsi for helper overlay: ${dtsi}"
	fi

	cp -f "${dtsi}" "${dtsi}.sd.bak"
	# Always restore the SD dtsi, even if the helper rebuild fails.
	trap 'mv -f "${dtsi}.sd.bak" "${dtsi}"' EXIT
	cat "${helper_overlay}" >> "${dtsi}"

	# Drop stale DT products so the helper rebuild picks up the overlay.
	rm -f "${helper_dir}/spl/u-boot-spl.dtb" \
		"${helper_dir}/spl/u-boot-spl-dtb.bin" \
		"${helper_dir}/spl/u-boot-spl-dtb.hex" \
		"${helper_dir}/spl/u-boot-spl.bin" \
		"${helper_dir}/dts/dt.dtb" \
		"${helper_dir}/u-boot.dtb" \
		"${helper_dir}/arch/arm/dts/"*.dtb

	oe_runmake -C ${S} O=${helper_dir} spl/u-boot-spl-dtb.hex

	trap - EXIT
	mv -f "${dtsi}.sd.bak" "${dtsi}"

	if [ ! -f "${helper_dir}/spl/u-boot-spl-dtb.hex" ]; then
		bbfatal "Helper SPL rebuild did not produce spl/u-boot-spl-dtb.hex"
	fi

	install -m 0644 "${helper_dir}/spl/u-boot-spl-dtb.hex" \
		"${B}/u-boot-spl-dtb-helper.hex"
	install -m 0644 "${helper_dir}/spl/u-boot-spl.dtb" \
		"${B}/u-boot-spl-helper.dtb"
}

do_deploy:append() {
	install -m 0644 "${B}/u-boot-spl-dtb-helper.hex" \
		"${DEPLOYDIR}/u-boot-spl-dtb-helper.hex"
	install -m 0644 "${B}/u-boot-spl-helper.dtb" \
		"${DEPLOYDIR}/u-boot-spl-helper.dtb"
}
