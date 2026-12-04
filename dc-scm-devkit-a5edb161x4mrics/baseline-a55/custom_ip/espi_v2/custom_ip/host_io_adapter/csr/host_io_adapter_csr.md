# Host I/O adapter CSRs

This map is a documented subset of the specification section "Host IO Bridge
CSR Registers" (`docs/OmniMC-eSPI-System-Specification.md`). The table under
"Host IO Adapter CSR" is the source for the generated files. `make csr-check`
validates it and fails if they are stale:

- `custom_ip/host_io_adapter/host_io_adapter_csr.sv`: the register block
  (AXI4-Lite; `custom_ip/espi_common/espi_avmm_axil.sv` puts it on the
  Avalon-MM `csr` port);
- `custom_ip/host_io_adapter/inc/host_io_adapter_regs.h`: offsets and field
  macros for firmware.

The decode is the fixed Phase 2 route to the endpoints enabled in the GUI:
COM1 (0x3F8-0x3FF), COM2 (0x2F8-0x2FF), KCS (0xCA2-0xCA3), SIO configuration
(0x2E-0x2F) and SIO notification (0x60B). Every other
port, and every port of a disabled endpoint, is unmapped. Differences from the specification:

- The routing shadow rows (`SELECT`, `BASE_SPAN`, `DEST`, `OFFSET`) and their
  `ACTIVE_*` read-backs are not implemented, and neither are `STATUS`,
  `CONTROL.APPLY` and `CONTROL.CLEAR_ERROR`: nothing can be applied while
  the decode is fixed. They come back with a routing profile that uses them.
- `PROFILE` reports the enabled endpoints (one fixed route each), not eight
  routing entries. Hardware loads it from the parameters every clock.
- `CONTROL.HOST_LOCK` is stored and read back in bit 1, and has no effect
  yet.

Offsets are bytes. In `target_sys` the adapter's CSRs are at 0x1000_0200, on
`target_cpu`. Offsets with no register read 0 and ignore writes.

## Host IO Adapter CSR

| Register | Address | Field | Bits | Access | Reset | HW Access | Description |
| --- | --- | --- | --- | --- | --- | --- | --- |
| PROFILE | 0x00 | | | | | internal | Active routing profile |
| | | VALUE | 31:0 | ro | 0x00010100 | | bits15:8 entries = enabled endpoints, loaded by hardware; bits31:16 profile ID 1 |
| CONTROL | 0x08 | | | | | internal | Routing controls |
| | | HOST_LOCK | 1 | rw | 0 | | Stored; reserved for a later profile |
| UNMAPPED_COUNT | 0x1C | | | | | external | Unmapped request diagnostics |
| | | VALUE | 31:0 | ro | 0 | | Accesses to a port no enabled endpoint decodes; saturates at 0xFFFFFFFF |
