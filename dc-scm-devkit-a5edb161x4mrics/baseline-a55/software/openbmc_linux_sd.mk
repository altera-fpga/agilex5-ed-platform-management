# OpenBMC Linux SD Build
# Required inputs: REVISION, INSTALL_ROOT_BINARIES, INSTALL_ROOT_ARTIFACTS
# Optional inputs: RESTORE_INSTALL
# Entry targets: clean-sw, build-sw, qspi-helper, qspi-helper-install, install-sw

THIS_MK_ABSPATH := $(abspath $(lastword $(MAKEFILE_LIST)))
THIS_MK_DIR := $(dir $(THIS_MK_ABSPATH))

# Enable pipefail for all commands
SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c

# Enable second expansion
.SECONDEXPANSION:

# Clear all built in suffixes
.SUFFIXES:

ifeq ($(strip $(INSTALL_ROOT_BINARIES)),)
$(error ERROR: INSTALL_ROOT_BINARIES was not defined before openbmc_linux_sd.mk was parsed)
endif

ifeq ($(strip $(INSTALL_ROOT_ARTIFACTS)),)
$(error ERROR: INSTALL_ROOT_ARTIFACTS was not defined before openbmc_linux_sd.mk was parsed)
endif

ifeq ($(strip $(REVISION)),)
$(error ERROR: REVISION was not set. Pass REVISION=<revision> on the command line)
endif

include $(THIS_MK_DIR)/openbmc_build_common.mk

ifneq ($(strip $(OPENBMC_KAS_CUSTOM_LINUX_DTS_FILE)),)
  OPENBMC_SD_OPTIONAL_DTB := $(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/$(basename $(OPENBMC_KAS_CUSTOM_LINUX_DTS_FILE)).dtb
else
  OPENBMC_SD_OPTIONAL_DTB :=
endif

OPENBMC_SD_WIC     := $(OPENBMC_SD_IMAGE_DIR)/obmc-phosphor-image-$(OPENBMC_KAS_MACHINE).wic
OPENBMC_SD_SPL_HEX := $(OPENBMC_SD_IMAGE_DIR)/u-boot-spl-dtb.hex
OPENBMC_SD_HELPER_SPL_HEX := $(OPENBMC_SD_IMAGE_DIR)/u-boot-spl-dtb-helper.hex
OPENBMC_SD_HELPER_SPL_DTB := $(OPENBMC_SD_IMAGE_DIR)/u-boot-spl-helper.dtb
OPENBMC_SD_HELPER_JIC := $(OPENBMC_SD_IMAGE_DIR)/qspi_helper.jic
OPENBMC_SD_HELPER_PFG := software/openbmc/scripts/qspi_helper.pfg
OPENBMC_SD_UBOOT_BIN_SCRIPT := software/openbmc/scripts/uboot_bin.sh

OPENBMC_SD_REBUILD_INPUTS := \
	$(shell find software/openbmc/meta-custom \
		software/openbmc/meta-altera-openbmc \
		software/openbmc/kas \
		-type f \( -name '*.bb' -o -name '*.bbappend' -o -name '*.cfg' \
		-o -name '*.dts' -o -name '*.dtsi' -o -name '*.patch' \
		-o -name '*.conf' -o -name '*.yml' \)) \
	software/openbmc/kas.yml

# FPGA First (HPS init after INIT_DONE): the fabric is configured from the .sof
# before the HPS boots, so there is no core.rbf. The OpenBMC image no longer
# embeds a core.rbf (FPGA_ENABLE_CORE_PGM_CONFIG=n), so build with an empty RBF.
$(OPENBMC_SD_WIC): $(OPENBMC_SD_REBUILD_INPUTS)
	cd software/openbmc && ./build.sh "" sd

	cd $(OPENBMC_SD_IMAGE_DIR) && \
		for ext in wic tar.xz manifest; do \
			if [ -f obmc-phosphor-image-$(OPENBMC_KAS_MACHINE).$$ext ]; then \
				cp -f obmc-phosphor-image-$(OPENBMC_KAS_MACHINE).$$ext obmc-phosphor-image-$(OPENBMC_KAS_MACHINE_STRIP).$$ext; \
			fi; \
		done

# The WIC recipe produces strip-named files and bare files as side effects.
# Declare dependency-only rules so make can resolve them on a clean build.
ifneq ($(OPENBMC_KAS_MACHINE),$(OPENBMC_KAS_MACHINE_STRIP))
$(OPENBMC_SD_IMAGE_DIR)/obmc-phosphor-image-$(OPENBMC_KAS_MACHINE_STRIP).wic \
$(OPENBMC_SD_IMAGE_DIR)/obmc-phosphor-image-$(OPENBMC_KAS_MACHINE_STRIP).tar.xz \
$(OPENBMC_SD_IMAGE_DIR)/obmc-phosphor-image-$(OPENBMC_KAS_MACHINE_STRIP).manifest: $(OPENBMC_SD_WIC)

OPENBMC_SD_NOSUFFIX_DEPLOY_FILES := \
	Image kernel.itb \
	u-boot-spl-dtb.bin u-boot-spl-dtb.hex \
	boot.scr.uimg u-boot.itb uboot.env
$(addprefix $(OPENBMC_SD_IMAGE_DIR)/,$(OPENBMC_SD_NOSUFFIX_DEPLOY_FILES)): $(OPENBMC_SD_WIC)
ifdef OPENBMC_KAS_CUSTOM_LINUX_DTS_FILE
$(OPENBMC_SD_IMAGE_DIR)/$(basename $(OPENBMC_KAS_CUSTOM_LINUX_DTS_FILE)).dtb: $(OPENBMC_SD_WIC)
endif
endif

# BitBake writes these beside the WIC. The rules only record that dependency
# and fail if the side-effect file is missing.
$(OPENBMC_SD_HELPER_SPL_HEX) $(OPENBMC_SD_HELPER_SPL_DTB): $(OPENBMC_SD_WIC)
	test -f $@ && touch $@

# QSPI helper JIC. Uses the helper SPL (QSPI first) and the SD u-boot.itb.
$(OPENBMC_SD_HELPER_JIC): \
		output_files/$(REVISION)_openbmc_linux_sd.sof \
		$(OPENBMC_SD_HELPER_SPL_HEX) \
		$(OPENBMC_SD_HELPER_PFG) \
		$(OPENBMC_SD_UBOOT_BIN_SCRIPT) \
		$(OPENBMC_SD_IMAGE_DIR)/u-boot.itb
	cp -f $(OPENBMC_SD_HELPER_PFG) $(OPENBMC_SD_IMAGE_DIR)/
	cp -f $(OPENBMC_SD_UBOOT_BIN_SCRIPT) $(OPENBMC_SD_IMAGE_DIR)/
	cp -f output_files/$(REVISION)_openbmc_linux_sd.sof $(OPENBMC_SD_IMAGE_DIR)/ghrd.sof
	cd $(OPENBMC_SD_IMAGE_DIR) && \
		./uboot_bin.sh && \
		quartus_pfg -c qspi_helper.pfg
	test -f $@

$(OPENBMC_SD_IMAGE_DIR)/u-boot.bin \
$(OPENBMC_SD_IMAGE_DIR)/qspi_helper.pfg \
$(OPENBMC_SD_IMAGE_DIR)/uboot_bin.sh: $(OPENBMC_SD_HELPER_JIC)
	test -f $@ && touch $@

OPENBMC_SD_HELPER_INSTALL_FILES := \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/qspi_helper.pfg \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/uboot_bin.sh \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/u-boot.bin \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/u-boot-spl-dtb-helper.hex \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/u-boot-spl-helper.dtb \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/qspi_helper.jic

.PHONY: qspi-helper qspi-helper-install
qspi-helper: $(OPENBMC_SD_HELPER_JIC)
qspi-helper-install: $(OPENBMC_SD_HELPER_INSTALL_FILES)

output_files/%_openbmc_linux_sd.sof : output_files/%.sof $(OPENBMC_SD_WIC)
	quartus_pfg -c -o hps_path=$(OPENBMC_SD_SPL_HEX) $< $@

$(INSTALL_ROOT_BINARIES)/%_openbmc_linux_sd.sof : output_files/%_openbmc_linux_sd.sof | $(INSTALL_ROOT_BINARIES)
	cp -f $< $@

$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/sdimage.tar.gz: $(OPENBMC_SD_WIC) | $(INSTALL_ROOT_BINARIES)
	mkdir -p $(dir $@)
	tar -chzf $@ -C $(dir $<) $(notdir $<)

$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/sdimage.tar.gz.md5sum: \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/sdimage.tar.gz
	cd $(dir $@) && md5sum $(notdir $(basename $@)) > $(notdir $@)

$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/%: $(OPENBMC_SD_IMAGE_DIR)/% | $(INSTALL_ROOT_BINARIES)
	mkdir -p $(dir $@)
	cp -f $< $@

OPENBMC_SD_ARTIFACT_FILES := \
	u-boot-spl \
	u-boot-spl.dtb \
	u-boot-spl.map \
	u-boot \
	u-boot.dtb \
	$(OPENBMC_KAS_LINUX_DTB) \
	obmc-phosphor-image-$(OPENBMC_KAS_MACHINE_STRIP).tar.xz

$(INSTALL_ROOT_ARTIFACTS)/software/openbmc_linux_sd/%: $(OPENBMC_SD_IMAGE_DIR)/% | $(INSTALL_ROOT_ARTIFACTS)
	mkdir -p $(dir $@)
	cp -f $< $@

$(OPENBMC_SD_IMAGE_DIR)/ghrd.stamp: \
		output_files/$(REVISION)_openbmc_linux_sd.sof \
		output_files/$(REVISION).sof \
		$(OPENBMC_SD_SPL_HEX) \
		| $(OPENBMC_SD_HELPER_JIC)
	cp -f output_files/$(REVISION)_openbmc_linux_sd.sof $(OPENBMC_SD_IMAGE_DIR)
	cp -f output_files/$(REVISION).sof $(OPENBMC_SD_IMAGE_DIR)
	cd $(OPENBMC_SD_IMAGE_DIR) && \
		cp $(REVISION)_openbmc_linux_sd.sof ghrd.sof && \
		quartus_pfg -c ghrd.sof ghrd.jic -o device=MT25QU256 -o flash_loader=$(FLASH_LOADER) -o hps_path=u-boot-spl-dtb.hex -o mode=ASX4 && \
		quartus_pfg -c -o hps_path=u-boot-spl-dtb.hex $(REVISION).sof ghrd.rbf
	touch $@

$(OPENBMC_SD_IMAGE_DIR)/ghrd.jic $(OPENBMC_SD_IMAGE_DIR)/ghrd.rbf: $(OPENBMC_SD_IMAGE_DIR)/ghrd.stamp
	test -f $@ && touch $@

OPENBMC_SD_POSTPROCESS_INSTALL_FILES := \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/u-boot-spl \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/ghrd.jic \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/ghrd.rbf

.PHONY: clean-sw
clean-sw:
	cd software/openbmc && ./clean_build.sh

.PHONY: build-sw
build-sw: $(OPENBMC_SD_WIC)

OPENBMC_SD_INSTALL_FILES := \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/sdimage.tar.gz \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/sdimage.tar.gz.md5sum \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/obmc-phosphor-image-$(OPENBMC_KAS_MACHINE_STRIP).tar.xz \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/obmc-phosphor-image-$(OPENBMC_KAS_MACHINE_STRIP).manifest \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/Image \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/kernel.itb \
	$(OPENBMC_SD_OPTIONAL_DTB) \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/u-boot-spl-dtb.bin \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/u-boot-spl-dtb.hex \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/boot.scr.uimg \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/u-boot.itb \
	$(INSTALL_ROOT_BINARIES)/software/openbmc_linux_sd/uboot.env \
	$(INSTALL_ROOT_BINARIES)/$(REVISION)_openbmc_linux_sd.sof

.PHONY: install-sw
install-sw : \
	$(OPENBMC_SD_INSTALL_FILES) \
	$(OPENBMC_SD_HELPER_INSTALL_FILES) \
	$(OPENBMC_SD_POSTPROCESS_INSTALL_FILES)\
	$(addprefix $(INSTALL_ROOT_ARTIFACTS)/software/openbmc_linux_sd/, $(OPENBMC_SD_ARTIFACT_FILES))
