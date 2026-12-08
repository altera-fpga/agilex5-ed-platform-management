ESPI_TARGET_ROOT := custom_ip/espi_v2
ESPI_TARGET_FW := $(ESPI_TARGET_ROOT)/fw
ESPI_TARGET_SYSTEM := $(wildcard $(ESPI_TARGET_ROOT)/src/vds/*/*.vds $(ESPI_TARGET_ROOT)/src/vds/*/ip/*.ip)
ESPI_TARGET_METADATA := $(wildcard $(ESPI_TARGET_ROOT)/custom_ip/*/*_hw.tcl $(ESPI_TARGET_ROOT)/custom_ip/*/*_sw.tcl)
ESPI_TARGET_HEADERS := $(wildcard $(ESPI_TARGET_ROOT)/custom_ip/host_io_adapter/inc/*.h $(ESPI_TARGET_ROOT)/custom_ip/irq_mapper/inc/*.h)

.PHONY: target-fw-build
target-fw-build: target_mem2.hex

$(ESPI_TARGET_FW)/target_bsp/settings.bsp: $(ESPI_TARGET_FW)/target_bsp/settings.bsp.orig
	cp $< $@

$(ESPI_TARGET_FW)/target_bsp/bsp/CMakeLists.txt: $(ESPI_TARGET_FW)/target_bsp/settings.bsp $(ESPI_TARGET_SYSTEM) $(ESPI_TARGET_METADATA) baseline_a55.qsf
	niosv-bsp -b=$(@D) -g $(ESPI_TARGET_FW)/target_bsp/settings.bsp

$(ESPI_TARGET_FW)/target_app/build/Makefile: $(ESPI_TARGET_FW)/target_bsp/bsp/CMakeLists.txt $(ESPI_TARGET_FW)/target_app/CMakeLists.txt
	cmake -B $(ESPI_TARGET_FW)/target_app/build $(ESPI_TARGET_FW)/target_app -DCMAKE_BUILD_TYPE=Release
	touch $@

$(ESPI_TARGET_FW)/target_app/build/app.elf: $(ESPI_TARGET_FW)/target_app/build/Makefile $(ESPI_TARGET_FW)/target_app/main.c $(ESPI_TARGET_HEADERS)
	cmake --build $(ESPI_TARGET_FW)/target_app/build

$(ESPI_TARGET_FW)/target_app/build/app.hex: $(ESPI_TARGET_FW)/target_app/build/app.elf
	elf2hex $< -o $@ -b 0x00000000 -w 32 -e 0x0000FFFF -r 4

target_mem2.hex: $(ESPI_TARGET_FW)/target_app/build/app.hex
	cp $< $@