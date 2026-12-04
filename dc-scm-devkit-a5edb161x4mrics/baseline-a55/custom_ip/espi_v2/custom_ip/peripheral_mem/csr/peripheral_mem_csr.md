# Peripheral-memory responder CSRs

This map follows the specification section "Memory Responder CSR Registers"
(`docs/OmniMC-eSPI-System-Specification.md`, H08). The table under
"Peripheral Mem CSR" is the source for the generated files. `make csr-check`
validates it and fails if they are stale:

- `custom_ip/peripheral_mem/peripheral_mem_csr.sv`: the register block
  (AXI4-Lite; `custom_ip/espi_common/espi_avmm_axil.sv` puts it on the
  Avalon-MM `csr` port);
- `custom_ip/peripheral_mem/inc/peripheral_mem_regs.h`: offsets and field
  macros for firmware.

Differences from the specification section:

- `OUTSIDE_COUNT` (0x1C) is added: accesses outside the window, which are
  answered with an error response.
- `PROFILE.MODE` is 0 (Avenue City absence) in this IP. The MMBI modes come
  with H11 (the Oak Stream profile project).

Offsets are bytes. Offsets with no register read 0 and ignore writes.

## Peripheral Mem CSR

| Register | Address | Field | Bits | Access | Reset | HW Access | Description |
| --- | --- | --- | --- | --- | --- | --- | --- |
| PROFILE | 0x00 | | | | | external | Memory behavior |
| | | MODE | 1:0 | ro | 0 | | 0 Avenue City absence (reads zero, writes ignored); 1 Oak MMBI IPMI and 2 extended MMBI are reserved for H11 |
| HOST_BASE | 0x04 | | | | | external | Decoded host window base |
| | | VALUE | 31:0 | ro | 0xF6810000 | | Host physical address of the window (the HOST_BASE parameter) |
| SPAN | 0x08 | | | | | external | Window byte count |
| | | VALUE | 31:0 | ro | 0x10000 | | The SPAN parameter |
| READ_COUNT | 0x0C | | | | | external | Read request count |
| | | VALUE | 31:0 | ro | 0 | | Reads inside the window; saturates at 0xFFFFFFFF |
| WRITE_COUNT | 0x10 | | | | | external | Ignored write count |
| | | VALUE | 31:0 | ro | 0 | | Writes inside the window; saturates at 0xFFFFFFFF |
| LAST_ADDR | 0x14 | | | | | external | Last host memory address |
| | | VALUE | 31:0 | ro | 0 | | Address of the last access, inside or outside the window |
| CLEAR | 0x18 | | | | | external | Diagnostic clear |
| | | COUNTERS | 0 | wo | 0 | | Write 1 to clear the counts and LAST_ADDR; an access on the same clock is still counted |
| OUTSIDE_COUNT | 0x1C | | | | | external | Out-of-window access count |
| | | VALUE | 31:0 | ro | 0 | | Accesses outside the window (answered DECODEERROR); saturates at 0xFFFFFFFF |
