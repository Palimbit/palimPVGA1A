# RGB held for the pixel period, 28 November 2026

Issue #17. Page numbers are the printed ones (19-xx). The datasheet is not
distributed with this repository. Everything here is simulation: nothing was
run on a board, and no fit or timing was done.

## What the datasheet says

Page 19-13, pin descriptions, RAMDAC interface:

> VID7-VID0  VIDEO (VD0-VD7): Pixel video output to DAC and color palette.

> PCLK  PIXEL CLOCK: Video pixel clock output used by the DAC to latch video
> signals VID0-7. Its source is one of the video clock inputs: VCLK0, VCLK1,
> or VCLK2 as determined by the Miscellaneous Output register. Note that
> VCLK0, 1 or 2 is divided by two in 320/360 pixel display mode to derive PCLK.

Page 19-51, Sequencer Clocking Mode register (3C5 index 01):

> Bit 3  Dot Clock Selection. 0 = Normal dot clock selected by VCLK0 input
> frequency (640 pixels). 1 = Dot Clock divided by 2 (320/360 pixels).

The DAC takes one pixel per PCLK, so the colour on the DAC output is constant
for the whole PCLK period, with or without the divided clock.

## What changes

The model runs the palette lookup on every fabric edge. The pixel enable marks
the start of each period. The text and graphics engines move on to the next
pixel within the period, so on the later edges of a period `red`, `green` and
`blue` already showed the next pixel's colour. The value at `pixel_ce_out` was
right, which is why a consumer that samples only there saw nothing wrong.
With the divided dot clock the period is two or more fabric edges long and
half of every doubled dot was wrong. Without the divided clock this only
happened on the longer periods of the fractional pixel enable.

The top now keeps the colour of the period's first edge (the `pixel_ce_out`
edge) and shows it until the next pixel enable. The change is the same in all
four tops: `rtl/profile256/palim_pvga1a_video.v`,
`rtl/scalable/palim_pvga1a_video.v` and both `rtl/monitor` wrappers.
Outputs at `pixel_ce_out`, HSYNC, VSYNC and the display enable are unchanged.

## Checks

`tests/pixel_hold_check.sv` is bound into the authored regression and compares
every edge of each pixel period with the value at its pixel enable.
`tools/test_pixel_hold.py` runs it on the current sources (every check passes)
and on the previous commit. There the regression still passes, the four
"corrected" checks fail and the control check passes. The "corrected" checks
are RGB in text and graphics, divided and undivided. The control check covers
HSYNC, VSYNC and the display enable.

In the regression on the previous commit, the edges that moved were:

| Mode | Edges checked | Moved |
| --- | --- | --- |
| text, undivided | 726,289 | 285,982 |
| text, divided | 838,201 | 350,084 |
| graphics, undivided | 1,239,825 | 607,972 |
| graphics, divided | 2,097,183 | 1,295,352 |

They are 0 on the current sources.
