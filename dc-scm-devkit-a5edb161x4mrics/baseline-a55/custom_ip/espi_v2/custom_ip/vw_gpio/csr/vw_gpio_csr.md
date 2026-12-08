# Virtual-wire GPIO CSRs

The table under "VW GPIO CSR" is the source for the generated files. `make
csr-check` validates it and fails if they are stale:

- `custom_ip/vw_gpio/vw_gpio_csr.sv`: the register block (AXI4-Lite;
  `custom_ip/espi_common/espi_avmm_axil.sv` puts it on the Avalon-MM `csr`
  port);
- `custom_ip/vw_gpio/inc/vw_gpio_regs.h`: offsets and field macros for
  firmware.

Group `g` is VW index `0x80 + g` (`GROUPS` groups, at most 32), four wires
each. Word `w` of the 128-bit arrays (`T2H_SW`, `T2H`, `H2T`, `H2T_CHG`) holds
groups `8w` to `8w + 7`, group `g` in bits `4(g mod 8) + 3 : 4(g mod 8)`.
`GP50` and `GP50_CHG` hold the 64 wires of indexes 0x50-0x5F the same way.
Every register is external: the IP keeps the state, because csr-gen writes a
whole internal field on any byte strobe. A write, or a write-1-to-clear,
changes only the bits in its enabled byte lanes.

Offsets are bytes. Offsets with no register read 0 and ignore writes.

## VW GPIO CSR

| Register | Address | Field | Bits | Access | Reset | HW Access | Description |
| --- | --- | --- | --- | --- | --- | --- | --- |
| INFO | 0x00 | | | | | external | Build parameters |
| | | GROUPS | 5:0 | ro | 0x10 | | GPIO groups (the GROUPS parameter): indexes 0x80 to 0x80 + GROUPS - 1 |
| | | GP50_EN | 8 | ro | 1 | | 1 when indexes 0x50-0x5F are received (the GP50_EN parameter) |
| | | BASE_INDEX | 23:16 | ro | 0x80 | | VW index of group 0 |
| CONTROL | 0x04 | | | | | external | Lock |
| | | LOCK | 0 | rw1s | 0 | | Write 1 to lock DIR and SRC until reset (after BIOS configures the platform, as the Avenue City vGPIO direction registers lock) |
| DIR | 0x08 | | | | | external | Group directions |
| | | VALUE | 31:0 | rw | 0xFFFFFFFF | | Bit g: 1 the group is Target-to-Host (the BMC drives it), 0 Host-to-Target. Writes are ignored while LOCK is set. The reset value is the DIR_RESET parameter |
| SRC | 0x0C | | | | | external | Target-to-Host sources |
| | | VALUE | 31:0 | rw | 0 | | Bit g: 1 the group's levels come from T2H_SW, 0 from the gpio_in pins. Writes are ignored while LOCK is set |
| IRQ_EN | 0x10 | | | | | external | Interrupt enables |
| | | H2T | 0 | rw | 0 | | Interrupt while any H2T_CHG bit is set |
| | | GP50 | 1 | rw | 0 | | Interrupt while any GP50_CHG bit is set |
| | | IGNORED | 2 | rw | 0 | | Interrupt while STATUS.IGNORED is set |
| STATUS | 0x14 | | | | | external | Event summary |
| | | H2T | 0 | ro | 0 | | Any H2T_CHG bit is set |
| | | GP50 | 1 | ro | 0 | | Any GP50_CHG bit is set |
| | | IGNORED | 2 | rw1c | 0 | | A received group was ignored: an index outside the GPIO and GP50 ranges, or a Target-to-Host group |
| SENT_COUNT | 0x18 | | | | | external | Groups sent |
| | | VALUE | 31:0 | ro | 0 | | Groups queued for GET_VWIRE; saturates at 0xFFFFFFFF |
| RECV_COUNT | 0x1C | | | | | external | Groups received |
| | | VALUE | 31:0 | ro | 0 | | Host-to-Target and GP50 groups applied; saturates at 0xFFFFFFFF |
| T2H_SW | 0x20-0x2F | | | | | external | Firmware Target-to-Host levels |
| | | VALUE | 31:0 | rw | 0 | | Levels sent for the groups whose SRC bit is 1 |
| T2H | 0x30-0x3F | | | | | external | Target-to-Host levels |
| | | VALUE | 31:0 | ro | 0 | | The levels of every Target-to-Host group, from the pins or T2H_SW |
| H2T | 0x40-0x4F | | | | | external | Host-to-Target levels |
| | | VALUE | 31:0 | ro | 0 | | The last levels the host sent for each Host-to-Target group (also on gpio_out) |
| H2T_CHG | 0x50-0x5F | | | | | external | Host-to-Target changes |
| | | VALUE | 31:0 | rw1c | 0 | | A bit is set when the host changes that wire; write 1 to clear |
| GP50 | 0x60-0x67 | | | | | external | GP50 levels |
| | | VALUE | 31:0 | ro | 0 | | The last levels the host sent on indexes 0x50-0x5F |
| GP50_CHG | 0x68-0x6F | | | | | external | GP50 changes |
| | | VALUE | 31:0 | rw1c | 0 | | A bit is set when the host changes that wire; write 1 to clear |
