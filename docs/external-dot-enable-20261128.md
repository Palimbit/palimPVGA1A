# External dot clock enable, 28 November 2026

Issue #18. Page numbers are the printed ones (19-xx). The datasheet is not
distributed with this repository. Everything here is simulation: nothing was
run on a board, and no fit or timing was done.

## What the datasheet says

The chip does not make its video clock; it receives it. Page 19-7, Clock
Selection pins:

> VCLK0  VIDEO CLOCK 0: This input is the video display clock for alphanumeric
> and graphics display modes. Typically, VCLK0 is 25.175 MHz to display 640
> pixels per horizontal display line. MCLK should be greater than or equal to
> VCLK0. The Miscellaneous Output Register bits 2 and 3, both set to 0, will
> select this clock if VCLK1 and VCLK2 are used as inputs.

> VCLK1  VIDEO CLOCK 1: This pin can be a second video display clock input or
> an output to external clock selection module. Pin direction is determined
> on Reset by a pull-up/down resistor on pin MD3. A VCLK1 input frequency of
> 28.322 MHz is used to display 720 pixels per horizontal line. [...]

Page 19-8 describes VCLK2 the same way, as a third input or an output to an
external clock selection module. Page 19-47, Miscellaneous Output bits 3 and 2:
00 selects VCLK0 (640 dots per line, 25.175 MHz); 01 selects VCLK1 (720 dots,
28.322 MHz) if Configuration Register bit 3 is 0; 10 selects VCLK2 (external,
user defined input) if Configuration Register bit 3 is 0; 11 is "Reserved.
Also selects VCLK2" under the same condition.

Page 19-13, PCLK: "Video pixel clock output used by the DAC to latch video
signals VID0-7. [...] VCLK0, 1 or 2 is divided by two in 320/360 pixel display
mode to derive PCLK." Page 19-51, Clocking Mode bit 3: "1 = Dot Clock divided
by 2 (320/360 pixels)".

## What the option does

`EXTERNAL_DOT_ENABLE=1` replaces the internal fractional tick with the input
`dot_ce`. The input carries one enable per edge of the video clock, at most one
per fabric clock (MCLK >= VCLK). The divide by two of Clocking Mode bit 3
stays in the component: a pixel enable on the first of every two dots,
restarted when the divide changes. Two new outputs, present in every build,
tell the board which clock to supply:

- `vclk_select`: Miscellaneous Output bits 3:2 as written;
- `pclk_divided`: Clocking Mode bit 3 as written.

The board picks or synthesises the selected clock and holds `dot_ce` low while
that clock is not valid, for example while a PLL changes frequency. The
component needs no separate ready input: without enables it does not advance.
The Configuration Register bit 3 output mode of VCLK1/VCLK2 is not modelled.

With the default (`EXTERNAL_DOT_ENABLE=0`) the input is ignored and every
output is the same as before on every clock.

## Checks

- `tools/test_options.py`, job `reference` against 7d3b81c, comparing every
  output on every clock: no difference with the default.
- `tools/test_external_dot.py` runs the authored regression with the option
  set and `dot_ce` at the internal tick's rates, on every edge, on two of every
  three edges and on a pseudo-random 7 of 8. All 25 frames pass pixel by
  pixel. It also runs the default build with a pseudo-random `dot_ce`, in
  lockstep with a default build whose `dot_ce` is 0.
- The `options` job of `tools/test_options.py` builds with the option set.
