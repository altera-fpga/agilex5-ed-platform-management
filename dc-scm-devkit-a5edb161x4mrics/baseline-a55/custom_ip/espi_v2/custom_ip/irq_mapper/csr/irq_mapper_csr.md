# IRQ mapper CSRs

The table under "IRQ Mapper CSR" is the source for the generated files. `make
csr-check` validates it and fails if they are stale:

- `custom_ip/irq_mapper/irq_mapper_csr.sv`: the register block (AXI4-Lite;
  `custom_ip/espi_common/espi_avmm_axil.sv` puts it on the Avalon-MM `csr`
  port);
- `custom_ip/irq_mapper/inc/irq_mapper_regs.h`: offsets and field macros for
  firmware.

Sources are numbered in this order: 0 COM1, 1 COM2, 2 the SIO mailbox, then
`KCS_PORTS` KCS channels, then `EXT_SOURCES` external inputs, then `SW_IRQS`
firmware IRQs. `INFO` gives the counts.

A route word (`EXT_ROUTE`, `SW_ROUTE`, `ACTIVE_ROUTE`) is: `[7:0]` IRQ (0-255),
`[8]` EN, `[9]` EDGE (send each assertion as a 1-then-0 pulse, 841685 §5.2.2.1;
otherwise the level is sent). `ACTIVE_ROUTE` adds `[10]` MOVING (the source has
left its old IRQ, which is deasserted before the new one is used) and `[16]`
LEVEL (the source's level).

Every register is external: the IP keeps the state, because csr-gen writes a
whole internal field on any byte strobe. A write changes only the bits in its
enabled byte lanes.

Offsets are bytes. Offsets with no register read 0 and ignore writes.

## IRQ Mapper CSR

| Register | Address | Field | Bits | Access | Reset | HW Access | Description |
| --- | --- | --- | --- | --- | --- | --- | --- |
| INFO | 0x00 | | | | | external | Build parameters |
| | | SOURCES | 5:0 | ro | 0x14 | | Sources in all (3 + KCS_PORTS + EXT_SOURCES + SW_IRQS) |
| | | KCS_PORTS | 10:8 | ro | 1 | | KCS channels (the KCS_PORTS parameter) |
| | | EXT_SOURCES | 19:16 | ro | 0 | | External inputs (the EXT_SOURCES parameter) |
| | | SW_IRQS | 28:24 | ro | 0x10 | | Firmware IRQs (the SW_IRQS parameter) |
| STATUS | 0x04 | | | | | external | State |
| | | HOLD | 0 | ro | 1 | | The Target holds IRQ events: eSPI Reset#, PLTRST# asserted or the VW channel disabled. The host's IRQ levels are deasserted and nothing is sent |
| | | EDGE_SHARED | 1 | rw1c | 0 | | An edge-type source shares its IRQ with another enabled source (841685 forbids it); the IRQ is sent as the level of its level sources |
| | | OFFER | 2 | ro | 0 | | An IRQ group is waiting for the Target to take it |
| SRC_LEVEL | 0x08 | | | | | external | Source levels |
| | | VALUE | 31:0 | ro | 0 | | Bit s: source s is asserted |
| SW_LEVEL | 0x0C | | | | | external | Firmware IRQ levels |
| | | VALUE | 15:0 | rw | 0 | | Bit n: firmware IRQ n is asserted |
| EVENTS | 0x10 | | | | | external | Groups sent |
| | | VALUE | 31:0 | ro | 0 | | IRQ groups the Target has taken; saturates at 0xFFFFFFFF |
| RESYNCS | 0x14 | | | | | external | Lost groups |
| | | VALUE | 31:0 | ro | 0 | | irq_evt_resync pulses (a GET_VWIRE carrying an IRQ group was cut); saturates |
| EXT_ROUTE | 0x20-0x3F | | | | | external | External-input routes |
| | | VALUE | 31:0 | rw | 0 | | Word e: the route of external input e. The reset value comes from the EXT_IRQ_RESET and EXT_EN_RESET parameters |
| SW_ROUTE | 0x40-0x7F | | | | | external | Firmware IRQ routes |
| | | VALUE | 31:0 | rw | 0 | | Word n: the route of firmware IRQ n |
| ACTIVE_ROUTE | 0x80-0xFF | | | | | external | Routes in use |
| | | VALUE | 31:0 | ro | 0 | | Word s: the route source s uses now, with MOVING and LEVEL |
| SENT | 0x100-0x11F | | | | | external | Levels sent |
| | | VALUE | 31:0 | ro | 0 | | Bit i of the 256: the last level the Target took for IRQ i |
