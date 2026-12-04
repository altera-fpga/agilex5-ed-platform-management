# Changes relative to the Quartus-released 16550

This copy is the staging point for changes that should be rolled into the
Quartus-released `altera_16550_uart`. Do not edit it for any other reason.
`git diff main -- custom_ip/altera_16550_uart/` shows every change made on a
branch; each is listed here.

## Baud rate from the fabric clock (CLOCK_HZ, UART_REF_CLOCK_HZ)

The released 16550 assumes its clock is the UART reference, so the divisor is
interpreted against `clk`. Legacy PC firmware (Avenue City among it) programs
the divisor as if the reference were 1.8432 MHz: divisor 1 is 115200 baud.
When the 16550 is clocked by an ordinary fabric clock, that firmware gets the
wrong baud rate.

Two parameters are added:

- `CLOCK_HZ`: the frequency of `clk`, in Hz. Default 100_000_000, as before
  this project; a design sets it to its own clock.
- `UART_REF_CLOCK_HZ`: the reference the programmed divisor is interpreted
  against. Default 1_843_200.

`altr_uart_clkgen` keeps the host-visible divisor and produces one
`baud_clken` at `UART_REF_CLOCK_HZ/divisor`, so the existing 16x bit timer
still yields `UART_REF_CLOCK_HZ/(16*divisor)`. DLAB or a zero divisor holds
the phase.

`_hw.tcl` elaboration fails when either parameter is not positive, when
`CLOCK_HZ` is less than `UART_REF_CLOCK_HZ`, and when the rate of the connected
clock is known (`clockRate` SYSTEM_INFO) and differs from `CLOCK_HZ`. A
standalone `ip-deploy` has no connected clock, so it passes `CLOCK_HZ`
explicitly. This project now sets 100_000_000 in `scripts/vds/create_target_sys.tcl`.

The mechanism was first proven on the Avenue City boot in
`personal.kbrunham.niosv-espi-play` commit `4a855a3` with a 100 MHz fabric
clock, and is checked here by `make -C sim/unit uart_baud` (divisor 1 at
25 MHz is 115200 baud).
