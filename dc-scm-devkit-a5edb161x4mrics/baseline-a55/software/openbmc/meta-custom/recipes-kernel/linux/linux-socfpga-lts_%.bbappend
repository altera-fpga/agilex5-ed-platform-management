# Append GSRD specific kernel config fragments and Patches.
FILESEXTRAPATHS:prepend := "${THISDIR}/device-tree:${THISDIR}/linux-socfpga-lts/configs:${THISDIR}/linux-socfpga-lts/patches:${THISDIR}/linux-socfpga-lts/files:"

python () {
    import os

    enable = d.getVar("FPGA_CORE_PGM_ENABLE") or "0"

    #
    # Handle CUSTOM_LINUX_DTS_FILE independently of FPGA_CORE_PGM_ENABLE:
    # the custom device tree is compiled into kernel.itb whenever it is set,
    # so the DT can be customized without enabling FPGA core programming.
    # This is required for FPGA First (no core.rbf, FPGA_CORE_PGM_ENABLE = 0),
    # where the already-configured fabric still needs a custom DT to describe it.
    # When core programming IS enabled a custom DTS is still mandatory.
    #
    custom_dts = d.getVar("CUSTOM_LINUX_DTS_FILE")

    if enable == "1" and not custom_dts:
        bb.fatal("CUSTOM_LINUX_DTS_FILE must be set when FPGA_CORE_PGM_ENABLE = 1")

    if custom_dts:
        # Compute DTB
        dtb = os.path.basename(custom_dts).replace(".dts", ".dtb")
        d.setVar("FPGA_LINUX_DTB_FILE", dtb)
    else:
        # Optional → do NOT fatal, but set DTB_FILE empty so no invalid append happens
        d.setVar("FPGA_LINUX_DTB_FILE", "")

    #
    # LINUX_DTS_FILE is ALWAYS required
    #
    linux_dts = d.getVar("LINUX_DTS_FILE")
    if not linux_dts:
        bb.fatal("LINUX_DTS_FILE must be set (base Linux DTS missing)")

    linux_dtb = os.path.basename(linux_dts).replace(".dts", ".dtb")
    d.setVar("LINUX_DTB_FILE", linux_dtb)
}


#KERNEL_DEVICETREE:append = " intel/${FPGA_LINUX_DTB_FILE}"
KERNEL_DEVICETREE:append = "${@(' intel/%s' % d.getVar('FPGA_LINUX_DTB_FILE')) if d.getVar('FPGA_LINUX_DTB_FILE') else ''}"


#IMAGE_BOOT_FILES:append = " ${FPGA_LINUX_DTB_FILE}"
IMAGE_BOOT_FILES:append = "${@(' %s' % d.getVar('FPGA_LINUX_DTB_FILE')) if d.getVar('FPGA_LINUX_DTB_FILE') else ''}"


SRC_URI:append = " file://agilex5.scc \
		   file://edac.scc \
		   file://gpio.scc \
		   file://initrd.scc \
		   file://jffs2.scc \
		   file://micrel.scc \
		   file://ubifs.scc \
           file://usbedac.scc \
           file://openbmc.scc \
"

# Critical Link MitySOM-A5E Mini board support patched onto altera-fpga socfpga-6.18.20-lts.
# Patches extracted from git.criticallink.com/git/linux-socfpga.git socfpga-6.18.2-lts
# (base commit 8227ddc4f5c7 — last Altera commit before CL Agilex5 additions). CL authorship retained.
# Patch 0018 Makefile hunk was adjusted for the 6.18.20 Makefile context (additional DTB entries).
SRC_URI:append = " \
    file://0001-dmaengine-altera-msgdma-Add-Avalon-Stream-Packet-Sup.patch \
    file://0002-dmaengine-altera-msgdma-Add-Wait-for-Write-Responses.patch \
    file://0004-mmc-sdhci-cadence-Implement-get_max_clock-for-Agilex.patch \
    file://0005-i3c-dw-Fix-unreleased-lock-in-error-path.patch \
    file://0006-i3c-dw-Fix-invalid-runtime-PM-calls-at-shutdown.patch \
    file://0007-dt-bindings-i3c-Add-sda-hold-time-ns-property.patch \
    file://0008-dt-bindings-i3c-dw-Restrict-minimum-sda-hold-time-ns.patch \
    file://0009-i3c-master-Add-device-tree-parameter-for-controlling.patch \
    file://0010-i3c-dw-Implement-SDA-hold-time-configuration.patch \
    file://0011-dt-bindings-gpio-mmio-Document-support-gpio-line-nam.patch \
    file://0012-dt-bindings-gpio-mmio-Add-compatible-for-Agilex-5-HP.patch \
    file://0013-gpio-mmio-Add-compatible-label-for-Agilex-5-HPS-GP-o.patch \
    file://0014-dt-bindings-trivial-devices-Add-pseudo-device-for-us.patch \
    file://0015-dt-bindings-vendor-prefixes-Add-Critical-Link.patch \
    file://0016-dt-bindings-intel-Add-Critical-Link-Agilex-5-platfor.patch \
    file://0017-arm64-configs-mity_a5e-Add-Critical-Link-Agilex-5-de.patch \
    file://0018-arm64-dts-intel-mity_a5e-Add-Critical-Link-Agilex-5-.patch \
    file://0019-dt-bindings-misc-Add-Critical-Link-mSGDMA-dma-buf-sh.patch \
    file://0020-dmaengine-altera-msgdma-Implement-terminate_all-and-.patch \
    file://0021-misc-cl-msgdma-Add-Critical-Link-mSGDMA-dma-buf-shim.patch \
    file://0022-arm64-dts-intel-mity_a5e-Add-DMA-example-overlay.patch \
    file://0023-arm64-configs-mity_a5e-Enable-the-CL-mSGDMA-dma-buf-.patch \
    file://0024-arm64-dts-intel-mity_a5e-Enable-eMMC-probing-on-the-.patch \
"

# Auto-add all DTS / DTSI into SRC_URI at PARSE TIME
python __anonymous () {
    import os

    layerdir = d.getVar("LAYERDIR_meta_custom")
    tree = os.path.join(layerdir, "recipes-kernel/linux/device-tree")

    if not os.path.isdir(tree):
        bb.fatal("Device-tree folder not found: %s" % tree)

    for fname in os.listdir(tree):
        if fname.endswith(".dts") or fname.endswith(".dtsi"):
            #bb.note("Adding to SRC_URI at parse time: %s" % fname)
            d.appendVar("SRC_URI", " file://%s" % fname)
}

do_patch:append() {

    DTS_SRC_DIR="${WORKDIR}/sources"
    DTS_DST_DIR="${S}/arch/arm64/boot/dts/intel"
    MAKEFILE="${DTS_DST_DIR}/Makefile"

    enable="${FPGA_CORE_PGM_ENABLE}"

    #
    # Install CUSTOM_LINUX_DTS_FILE whenever it is set (independent of
    # FPGA_CORE_PGM_ENABLE) so a custom device tree is compiled into the
    # kernel even when FPGA core programming is disabled (FPGA First).
    #
    if [ -n "${CUSTOM_LINUX_DTS_FILE}" ]; then
        if [ ! -f "${DTS_SRC_DIR}/${CUSTOM_LINUX_DTS_FILE}" ]; then
            bbfatal "CUSTOM_LINUX_DTS_FILE ${CUSTOM_LINUX_DTS_FILE} not found in ${DTS_SRC_DIR}"
        fi

        install -m 0644 "${DTS_SRC_DIR}/${CUSTOM_LINUX_DTS_FILE}" "${DTS_DST_DIR}"
    fi

    #
    # Copy all DTSI files into kernel source
    #
    find "${DTS_SRC_DIR}" -type f -name "*.dtsi" | while read DTSI; do
        BASENAME=$(basename "${DTSI}")
        install -m 0644 "${DTSI}" "${DTS_DST_DIR}/${BASENAME}"
    done

    #
    # Add DTB entry to kernel Makefile whenever a custom DTB is defined
    #
    if [ -n "${FPGA_LINUX_DTB_FILE}" ]; then
        if ! grep -Fq "${FPGA_LINUX_DTB_FILE}" "${MAKEFILE}"; then
            echo "dtb-\$(CONFIG_ARCH_INTEL_SOCFPGA) += ${FPGA_LINUX_DTB_FILE}" >> "${MAKEFILE}"
        fi
    fi
}


addtask do_patch after do_unpack before do_configure
