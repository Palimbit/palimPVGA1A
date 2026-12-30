# Input Status 1 from the CRTC registers, 28 November 2026

Issue #19. Page numbers are the printed ones (19-xx). The datasheet is not
distributed with this repository. Everything here is simulation: nothing was
run on a board, and no fit or timing was done. The counter and its oracle were
written from these pages only.

## What the datasheet says

- 19-48, Input Status Register 1 (3?A): bit 3 "Vertical Retrace Status. 0 =
  Vertical frame is displayed. 1 = Vertical retrace is active." Bit 0
  "Display Enable Status. 0 = CRT screen display in process. 1 = CRT screen
  display disabled for horizontal or vertical retrace interval." Bits 7-6 and
  2-1 reserved; bits 5-4 colour plane diagnostics.
- 19-56: Horizontal Total, "the total number of characters including retrace
  time less 5"; Horizontal Display Enable End, "displayed characters less 1".
- 19-57: Vertical Total, "Raster Scan Line Total Less 2", ten bits with bits 8
  and 9 in Overflow bits 0 and 5; Overflow bits 1/6 (vertical display end bits
  8/9) and 2/7 (vertical retrace start bits 8/9).
- 19-60: Vertical Retrace Start, the lower eight bits of a ten-bit value.
  Vertical Retrace End bits 3-0, the "scan count at which vertical sync becomes
  inactive": the start value plus the width "W", four bits. Vertical Display
  Enable End, "where the active display frame ends ... in scan lines minus 1".
- 19-63: CRT Mode Control bit 2, "Horizontal Retrace Clock Rate Select For
  Vertical Timing Counter. 0 = Selects horizontal retrace clock rate. 1 =
  Selects horizontal retrace clock rate divided by 2."
- 19-47 (Miscellaneous Output bits 3:2), 19-51 (Clocking Mode bit 3 divides the
  dot clock by two, bit 0 selects 8 or 9 dot characters), 19-90 (PR2 bits 4:3:
  IBM 8/9 dots, 7, 9 or 10 dots).

## Design

`STATUS_FROM_REGISTERS=1` adds a free-running count to every top:

- a dot enable from the live clock selection: the internal tick with
  Miscellaneous Output bits 3:2 as written, or `dot_ce` with
  `EXTERNAL_DOT_ENABLE`, divided by two when Clocking Mode bit 3 is set;
- a dot count to the character width, a character count to CRT00+5 and a
  scan-line count to the vertical total, stepped once per line, or once per
  two lines with CRT17 bit 2;
- display enable while the character count is below CRT01+1 and the line count
  below the vertical display end + 1. Status bit 0 is its inverse;
- vertical retrace from the line on which the count reaches the retrace start
  to the first later line whose low four bits equal CRT11[3:0]; the count wraps
  at the vertical total on the way.

The count runs whether or not an engine accepts the mode, and it never
restarts. The engines keep their own rasters. An engine that has primed waits
until the count is within four pixels of its origin before it starts its own
CRTC count, which takes the start address and the panning. 3DAh therefore
stands to those latch points as on the chip, and a mode change does not break
the retrace period that a BIOS measures.

Correction of 29 November 2026: the first version restarted the count at the
engine's first display-enable edge. The graphics engine shows its first pixel
about 129 pixel enables after its CRTC count starts, so 3DAh lagged the latch
points by that much: a program that writes the start address or the panning
after the retrace would miss the frame. Restarting the count at all also
breaks the period a BIOS times across a mode change. The picture still lags
3DAh by the engine's output pipeline, a constant shift of the image that
software does not see.

## What the datasheet leaves open

- Bit 0: the text names the retrace intervals, the name says display enable.
  The model uses display enable (the horizontal and vertical display ends),
  not the blanking or retrace registers.
- The point in the line at which the line count steps (here: at the end of
  the horizontal total), and therefore the exact clock of the retrace edges.
- CRT11[3:0] equal to the start's low four bits: here the retrace lasts until
  the match sixteen lines later.
- CRT17 bit 7 ("Hardware Reset ... retrace outputs inactive") describes the
  outputs; the status count is not stopped by it.

## Checks

`tests/status_registers_tb.sv` programs six layouts that no engine accepts (one of them, 720x400 at 9 dots divided, is also the old fixed count and serves as a control):
480 lines with 8 dots, 40 columns with 8 dots and the divided clock, CRT17
bit 2, 10-dot characters, and 7-dot characters with a retrace that crosses
the vertical total.
It checks the line period, the display-enable run, the enabled lines per
frame, the frame period, the retrace width and the retrace position against
values computed from the pages above. `tools/test_status_registers.py` runs
it on the current sources, with the internal tick and with `dot_ce`, and on
the previous commit, where every "corrected" check fails and every "control"
check passes. It also runs the authored regression with the option and counts
the clocks on which the register status and the running engine's display
enable or retrace differ.
