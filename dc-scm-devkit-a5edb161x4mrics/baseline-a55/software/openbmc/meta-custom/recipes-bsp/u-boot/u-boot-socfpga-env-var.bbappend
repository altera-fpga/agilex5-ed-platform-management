SUMMARY = "U-boot boot environment for Altera SoCFPGA devices"
DESCRIPTION = "Sets the boot source for Second stage boot loader"
LICENSE = "MIT"

do_configure() {
    if [ -n "${SSBL_BOOT_SRC}" ]; then
        sed -i -e "s/boot_targets=.*/boot_targets=${SSBL_BOOT_SRC}/" ${UNPACKDIR}/u-boot-env.txt
    else
        bbwarn "SSBL_BOOT_SRC is empty!, configure the boot source.."
    fi

    if [ -n "${KERNEL_BOOTARGS}" ]; then
        sed -i -e "s|^custom_bootargs=.*|custom_bootargs=${KERNEL_BOOTARGS}|" ${UNPACKDIR}/u-boot-env.txt
    fi

    # Override MTD partition sizes for 512Mb (64MB) QSPI flash
    # Change from default 66m(u-boot),190m(root) to 12m(u-boot),52m(root)
    sed -i -e "s/66m(u-boot),190m(root)/12m(u-boot),52m(root)/" ${UNPACKDIR}/u-boot-env.txt
    sed -i -e "s/66m(qspi_uboot),190m(qspi_root)/12m(qspi_uboot),52m(qspi_root)/" ${UNPACKDIR}/u-boot-env.txt

    # Pin the BMC NIC MAC so U-Boot stops generating a fresh random MAC each
    # boot. On the DC-SCM carrier the wired port is EMAC1 (gmac1): in U-Boot's
    # control DT it is alias ethernet1 -> "eth1" (reads eth1addr), and in the
    # kernel DT it is alias ethernet0, which U-Boot's FDT fixup populates from
    # "ethaddr". Set both to the same value so whichever path is used gets a
    # stable MAC; with no MAC env U-Boot randomizes and fixes up the kernel FDT
    # with that random value, so the DHCP server treats every reboot as a new
    # client and hands out a different IP. Keep in sync with the systemd
    # .network ClientIdentifier=mac.
    if ! grep -q '^eth1addr=' ${UNPACKDIR}/u-boot-env.txt; then
        printf 'eth1addr=02:00:00:a5:01:3b\nethaddr=02:00:00:a5:01:3b\n' >> ${UNPACKDIR}/u-boot-env.txt
    fi

    # FPGA First: the SDM configures the fabric from the .sof before the HPS
    # boots, so there is no core.rbf and nothing enables the HPS<->FPGA bridges.
    # The bridges must be up before Linux boots or fabric peripherals (e.g. the
    # micrel PHY / ethernet) are unreachable. Prepend "bridge enable" to bootcmd
    # so autoboot does it automatically (equivalent to the manual
    # "bridge enable; boot" sequence). On this board SD/mmc0 boot loads this env
    # from FAT (CONFIG_ENV_IS_IN_FAT, part 0:1), so the bootcmd here is the one
    # that runs. Only prepend once.
    if ! grep -q "^bootcmd=bridge enable;" ${UNPACKDIR}/u-boot-env.txt; then
        sed -i -e "s|^bootcmd=run distro_bootcmd|bootcmd=bridge enable; run distro_bootcmd|" ${UNPACKDIR}/u-boot-env.txt
    fi
}
