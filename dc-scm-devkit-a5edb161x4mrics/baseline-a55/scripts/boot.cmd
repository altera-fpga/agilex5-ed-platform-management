mw 0x10d120e4 0
if ext2load mmc 0:2 ${loadaddr} /lib/firmware/baseline_a55.core.rbf && fpga load 0 ${loadaddr} ${filesize}; then
	bridge enable
	mw 0x10d120e4 1
else
	echo "*** FPGA configuration failed, not continuing the boot ***"
	exit 1
fi
gpio clear 3; sleep 1; gpio set 3
ext2load mmc 0:2 ${kernel_addr_r} /boot/Image
ext2load mmc 0:2 ${fdt_addr_r} /boot/baseline_a55.dtb
setenv bootargs console=ttyS0,115200 root=${mmcroot} rw rootwait;
booti ${kernel_addr_r} - ${fdt_addr_r}
