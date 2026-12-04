# espi_target

Port of `intel_espi_slave` v20.0.0 from
`/tmp/kbrunham/gitroot/personal.kbrunham.niosv-espi-play` commit `4a855a3`
(itself imported from the Quartus 19.1.7 slave and updated for Avenue City).

The RTL keeps the play-repo link modes, including quad I/O at 25 MHz with CRC,
the open-drain alert parameter, and the peripheral and virtual-wire channels.

These Avenue City stand-ins are not in this IP:

- `superio_reads.hex` and `kcs_reads.hex`
- the embedded `altera_16550_uart`
- address compares for `0x2E`, `0x3F8`, `0xCA2`, `0xF68100`, and `0xF68180`

Removed in remediation R5 (6a):

- the fixed `pc_portXX` decode, its `PC_PORTxx_EN` / `PC_PORTxx_OUTPUT` /
  `PORTxx_DWIDTH` parameters and the `pc_conduit` ports. That decode compared
  only the low byte of the port, so it also matched 0x180, 0x280 and so on.
  Port 0x80 is now an ordinary `host_adapter` port;
- the Super I/O and KCS ROM pointers, the canned-byte selects and the
  `com1_*` stub ports. The `uart_*` names inside the IP are now `pc_io_*`;
- `invalid_ioport_addr`'s fixed-port range check (every port goes to `host_adapter`).

Changed in R5 (6a):

- VW index 0x81 (GPIO expander) comes from the `gpio_expander_in[3:0]` input
  and is sent whenever that input changes. It was derived from `vw_irq1[3:0]`
  and sent once. The data byte repeats the input in both nibbles, which is
  what the Avenue City capture shows (`sim/tests/boot_vectors/link_vwire.txt`
  line 10: `GET_VW 1 81 11`);
- the reserved short-length encoding (`[1:0] == 2'b10`) is an invalid command
  for IORD, IOWR, MEMRD32 and MEMWR32 short, and causes no `host_adapter` cycle;
- with `OPEN_DRAIN_ALERT_EN=1`, General Configuration bit 23 selects an
  open-drain ALERT#: released when idle, only ever driven low;
- the CRC-8 comes from `custom_ip/espi_common/espi_crc8_pkg.sv`, shared with
  the Host.

Deliberately kept (decided at the R5 review, D1):

- the one-group `GET_VWIRE` cap. The Avenue City EC answers one group per
  GET_VWIRE (every `GET_VW` in `link_vwire.txt` has count 1). With the cap
  lifted, the boot replays get FATAL_ERROR responses, so the multi-group path
  has a defect of its own. It is listed in
  `docs/architecture/next-work.md`.

Changed in R5 (6b):

- `host_adapter` is an Avalon-MM style initiator (T1): a read or write is held until
  `pc_io_waitrequest` is low, and a read's byte is `pc_io_readdata[7:0]` with
  `pc_io_readdatavalid` (`pc_io_readdata` is 32 bits). The Target already
  sends the WAIT_STATEs the controller allows (General Configuration
  `[15:12]`, 0 meaning 16). If the access is still busy as the last of them
  starts, the response is NON_FATAL_ERROR with no data; the access still
  completes on the bus and its data is dropped. With a maximum of 2 or less
  there is no such byte, so the Target sends one extra WAIT_STATE to decide.
  A short I/O that arrives while an earlier access is busy is not issued.
- the memory request replaces `mon_*`: `mem_req_valid`, `mem_req_write`,
  `mem_req_length` (1, 2 or 4) and `mem_req_address[31:0]` describe the short
  MEMRD32/MEMWR32 being received, valid from the end of its address to the end
  of the command. The client answers by the command's CRC byte on
  `mem_rsp_defer`, `mem_rsp_accept` and `mem_rsp_data`.
- NON_FATAL_ERROR for the busy client is the spec's answer (D3, confirmed at
  the R5 review). The `host_adapter` access starts before the command's CRC byte is
  checked, so a command with a bad CRC can still reach the client; that is
  listed in `docs/architecture/next-work.md`.

Fabric clock (D2, R6 and R7): the Target oversamples `espi_clk` in its own
clock and needs at least four times the eSPI clock (`scripts/sweep-target-clock.sh`:
the link fails at 2:1 and ALERT# timing at 3.2:1). The `CLOCK_HZ` parameter
(not an HDL parameter) states that clock; `_hw.tcl` rejects a `CLOCK_HZ`
below 80 MHz, which the mandatory 20 MHz needs, and one below four times the
`MAX_FREQ_RANGE` frequency. In `target_sys` the Target runs at 100 MHz and
advertises 20 MHz. The unit bench also runs it at 100 MHz.

Pins (R7): `espi_data` and ALERT# are split into `espi_data_i`,
`espi_data_o`, `espi_data_oe`, `espi_alert_n_o` and `espi_alert_n_oe`. The
enables match the old tri-state conditions; the integrating top resolves the
wires.

`make ip-lint` (`scripts/ip-lint.sh`) fails if any of the removed items comes
back.

Resets (2026-11): every `clk`-domain flop resets synchronously, and the reset
interface is `synchronousEdges BOTH`. eSPI Reset# arrives on a pin,
asynchronous to `clk`, and the port used it as an asynchronous reset with no
synchronizer (assertion and release both unsynchronized). `espi_slave` now
synchronizes it (`espi_reset_clk_n`, two flops, asynchronous assertion) for the
`clk` domain and the VW channel. The raw pin still gates the output enables and
resets the `espi_clk` domain, whose 13 flops keep an asynchronous reset
because `espi_clk` stops between frames. The resets derived from logic
(`channel_reset_n`, `vw_index_*_reset_n`, `vw_tx_reset_n`,
`chan0_config_reset_n`) are now synchronous, so a glitch on them can no longer
reset a flop. The VW FIFOs' `scfifo` uses `sclr` only. Every `always` is now
`always_ff` or `always_comb`.

The unit bench answers `host_adapter` and the memory request from the captured
sequences in `sim/unit/platform_reads/` (`platform_responder`).

Multi-byte short I/O (2026-11): a 2- or 4-byte PUT_IORD_SHORT or
PUT_IOWR_SHORT issued one access at the first port with data byte 0, so the
other bytes were lost (reads returned zeros). `espi_pc_channel` now runs one
`pc_io` byte access per byte at successive ports, assembles read data in
`port_bytes` (the response data), and keeps `pc_io_busy` set until the last
access, so WAIT_STATE covers them all. A giveup stops the remaining accesses.
`host.raw_io_short` covers it.

Peripheral memory review fixes (2026-11, #34):
- A short memory write also fired the I/O write launch, so every
  PUT_MEMWR32_SHORT wrote I/O ports at its upper address bytes. The launch now
  requires an I/O write. `host.raw_mem_short` checks that no port is written.
- A deferred read whose response arrived before the command CRC was checked
  queued a completion and held NP_FREE low even when the command was then
  rejected. The result is now held until the CRC is accepted, and discarded
  (with NP_FREE released) on a bad CRC or an aborted frame.
  `espi_memrd_bad_crc_test` covers it.
- The completion copied the live `pc_mem_readdata` a clock after the valid
  edge; it now uses the bytes taken on that edge.
- A failed memory access kept `pc_io_error` set past its frame's end, so the
  next command answered NON_FATAL_ERROR too. The frame end now clears it
  first. `host.raw_mem_short` reads a port right after a failed write.
- A deferred read given up after the WAIT_STATE allowance (NON_FATAL_ERROR)
  still queued a completion when its `pc_mem` response came after the frame
  ended (the error had cleared, `mem_cmd_ok` had not), or on the clock before
  the registered giveup; a later read could take that stale completion. The
  access is now marked abandoned when it is given up or its frame ends while
  it is in flight, its late result is discarded (no completion, no error for
  the next command, NP_FREE released), and a giveup also drops a completion
  not yet queued. `host.mem_late_rsp` sweeps the response delay across the
  allowance, clock by clock at the giveup point, and past the frame's end.
- A short I/O or memory command reaching its launch point while an
  abandoned access was still pending was silently not issued; if the old
  access retired during its WAIT_STATEs it was then answered DEFER with no
  completion, or ACCEPT for a write that never happened. Such a command is
  now answered NON_FATAL_ERROR (`launch_blocked`). `host.mem_blocked` sweeps
  the old response across the new command's WAIT_STATEs.

Virtual wires (2026-11, eSPI Phase 3c):
- ERROR_FATAL and ERROR_NONFATAL (index 5 bits 1 and 2, valid bits 5 and 6)
  were missing; Table 25 makes receiving ERROR_FATAL required of the host, so
  the Target must be able to send it. New `vw_conduit` inputs `error_fatal`
  and `error_nonfatal`, sent with their valid bit when they change.
- Index 0x81 sent `gpio_expander_in` as both the values and the valid bits,
  so a wire going from 1 to 0 was marked not valid and the host never saw it.
  The valid bits now mark the wires that changed since the last send, either
  way (the capture's first 0x81 group, 0x11, is unchanged).
- On PLTRST# falling the port cleared General Configuration (08h: I/O mode,
  frequency, CRC, alert mode) and the VW channel enable (20h). 841685 6.2.1
  resets 08h only with eSPI Reset# and in-band RESET, and 20h only with eSPI
  Reset#; clearing them dropped a Quad link and left the host unable to send
  PLTRST# high. Removed (user decision: follow the spec). The Avenue City
  capture retrains after PLTRST# low (08h and 20h at their defaults), which
  is what eSPI Reset# with PLTRST# gives: on Birch Stream ESPI_RESET_N
  asserts on every PLTRST_N assertion (Intel 726890 rev 1.5, 2.4.1), so the
  boot replay pulses eSPI Reset# there (the capture records no reset pins). `host.vw_put_all` (also at Quad
  66 MHz) checks that 08h and 20h survive PLTRST#.
- Index 4, 5, 6, 0x40, 0x45, 0x46, 0x81 and the IRQ indexes: a change flag
  was cleared on every clock its index was being served, so a change that
  arrived in that window (ERROR_NONFATAL a clock after ERROR_FATAL) was never
  sent. Flags now clear only on the clock their group is staged. A group is
  staged only when the VW FIFO has room and no put is in flight, so none is
  dropped (and the 0x81 shadow always matches the host).
- With the VW FIFO completely full (32 groups), scfifo's `usedw` reads 0, so
  GET_VWIRE advertised a count of 0 - 1 (64 groups) and the response was
  malformed. A full FIFO now counts as 32. `host.vw_stress` fills it.
- PLTRST# falling flushed the Target-to-Host queue and reset every edge
  shadow and change flag to its reset value, so a queued change of a wire
  outside the PLTRST# reset was lost: an ERROR_FATAL deassertion, or a GPIO
  on index 0x81 back at its reset level, stayed asserted at the host. The
  channel now keeps the host's view of indexes 4, 5, 0x40, 0x45, 0x46 and
  0x81 (reset by eSPI Reset#, updated from each group GET_VWIRE takes), those
  shadows no longer reset on PLTRST#, and the flush re-arms each wire whose
  level differs from the host's view (the 0x81 valid bits are taken against
  it too). The IRQ wires still restart. `host.vw_pltrst_keep` covers it.
- GET_VWIRE pops its group during the response header, and the host-view
  shadows took the group then, so a frame cut before its CRC lost the group
  and the shadow claimed the host had it (#35). The shadows now update
  provisionally and commit only at the host's sample of the last CRC bit (the
  first rising-edge byte boundary after the CRC byte starts). A cut frame
  rolls them back and re-arms what it lost: each tracked wire whose input
  differs from the host's level, a whole 0x81 group, all of index 6, or the
  IRQ byte. `host.vw_cut_rsp` covers it. The re-sent 0x81 group carries
  all four valid bits through a flag held until it is staged, so a wire that
  changes between the cut and the re-send is not left invalid. With the
  generic ports (3c2), a lost `vw_out` client group pulses `vw_out_resync`,
  so `vw_gpio` re-sends its groups whole (its `resend` flag holds all four
  valid bits the same way).

Generic virtual-wire ports (2026-11, eSPI Phase 3c2, version 20.5.0): the
fixed index 0x81 logic and its `gpio_expander_in` input are removed. A new
`vw_ext` conduit carries `vw_out` (a valid/ready request for any
Target-to-Host group, taken in 0x81's old slot of the staging priority, one
clock after the channel is enabled so the Target's own wires go first, as the
capture shows) with `vw_out_reset` (the queue flush), and `vw_in` (every
PUT_VWIRE group the Target does not decode, held in a 128-entry ring and
released only when the frame's CRC was good). `vw_gpio` provides 0x81 and
the rest of the vGPIO range on it.

IRQ events (2026-11, eSPI Phase 3d, version 20.6.0): the `vw_irq0` and
`vw_irq1` inputs are removed. They sent a whole index-0 or index-1 byte when
its bit 7 changed, so they carried one IRQ event at a time with no way to
tell the source it had gone out, and `target_fpga_top.sv` OR'd COM1 into
bit 7 (IRQ 0, not IRQ 4). A new `irq_evt` conduit takes one Interrupt Event
group at a time (valid/ready, in index 0's staging slot); `irq_evt_hold` is
high while the host's IRQ levels are deasserted (eSPI Reset#, PLTRST#
asserted, channel disabled) and `irq_evt_resync` pulses when a cut GET_VWIRE
lost an IRQ group, with that group on `irq_evt_lost` (#37 review: the client
re-sends an edge pulse whose high half was lost). `irq_mapper` drives it.

Generic virtual-wire review fixes (2026-11, #36):
- `vw_out_reset` was high for both eSPI Reset# and the PLTRST# flush, and
  `vw_gpio` then took the host's view as all 0, so a queued group lost in the
  flush whose wires were back at 0 was never sent again. `vw_out_reset` is
  now eSPI Reset# only, and a new `vw_out_resync` pulses at the PLTRST#
  flush; `vw_gpio` then re-sends every Target-to-Host group whole.
  `host.vw_pltrst_keep` covers it.
- A PUT_VWIRE cut short (CS# high after a group, before the CRC byte) set no
  error flag, so its groups reached `vw_in` and the Target's own wires.
  Such a frame is now discarded like one with a bad CRC (841685 Table 24).
  `espi_vw_in_crc_test` cuts frames after one group, after two, and for
  SLP_S3#.
- `vw_out_ready` could pulse on the PLTRST# flush clock, when the staging
  registers reset instead of queuing the group, so the client counted a
  group as taken that was never queued. Ready is now gated by the queue's
  reset. `host.vw_flush_offer` sweeps a vGPIO change across the flush with a
  bench check on ready.

Phase 4 error handling (2026-11, eSPI Phase 4, `host.err_*` in the Host
bench):

- `espi_condt_det`: `rx_detect_crc_nxt/_nxt2` and `trigger_tar_spistg1/2`
  (espi_clk domain) are reset by `condition_reset_n` (CS# high) like the other
  per-frame flops. A frame cut right after its command CRC left "CRC seen" in
  them at its last falling edge; kept, it fired the turnaround inside the next
  command, which went unanswered (the "first command after a cut" finding of
  the #33 review). `espi_pc_io_abort_write_test` and `espi_vw_in_crc_test` no
  longer send a resynchronizing GET_STATUS.
- `espi_condt_det`: `ws_counter` also clears on `stop_det`. A frame cut during
  its WAIT_STATEs left a partial count, so the next frame had too few (and one
  cut hung the next response).
- `espi_slave`: the payload and read-request size checks use the whole 12-bit
  length field (0 is 4096), not `length_byte`'s low 7 bits; a 128-byte read
  request was accepted (Table 24 requires FATAL_ERROR). The rx shifter takes
  it when the length's second byte arrives (`length_full`): `header_byte` is
  a 4-entry ring, so a memory packet's address bytes overwrote the length
  slots before the check (#41 review: 128 bytes at 0x2010 read as 16 and
  were accepted, 4 bytes at 0x2050 read as 80 and were refused).
- `espi_pc_channel`: new `pc_io_wait` (busy, and the command is a short I/O or
  short memory cycle) drives the response FSM's wait and give-up instead of
  `pc_io_busy`. Any command arriving while an abandoned access was still
  finishing waited out the WAIT_STATEs and was answered NON_FATAL_ERROR,
  GET_STATUS included.
- Still open: D3 (a short I/O with a bad command CRC reaches `host_adapter`),
  `host.err_io_crc` in `KNOWN_FAIL` until Phase 6.

Phase 4, resets (841685 8.3):

- `espi_slave`: PUT_PC and PUT_NP without FREE check the FREE that GET_STATUS
  advertises (FIFO room, PLTRST# high, Peripheral channel enabled), not the
  FIFO room alone. A PUT while PLTRST# was low was accepted although the
  status said PC_FREE/NP_FREE 0; Table 24 requires FATAL_ERROR.
- `espi_slave`: new auto-acknowledge register (avmm 0x1C, reset 0x7, reset by
  `reset_n` only). Bit 0 SUS_WARN#, bit 1 OOB_RST_WARN, bit 2 HOST_RST_WARN:
  while set, the matching ACK wire follows its WARN and the `vw_conduit`
  input is ignored, as the AST2600's ESPI080[2:0]. Clear a bit to answer
  from firmware.
