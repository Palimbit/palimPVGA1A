# Panning written inside a line of a graphics mode (2026-12-25)

A write of Horizontal Pixel Panning (AC13), or of the byte panning in CRT08
bits 6-5, while a line of a graphics mode was on the screen could stop the
graphics engine or move the picture, and it stayed so until the next change of
the display format. A program that writes them in the vertical retrace did not
reach it.

## Cause

The number of 32-dot groups that a line needs (of 16 dots in mode 5Eh) depends
on both registers: 640 dots take 20 groups with panning 0 and 21 with any other
value. The engine kept the count of the beginning of the line for the raster,
but gave the live count to the scanout, which ends the fetch of the line with
it.

- From 21 groups to 20 after the fetch had passed group 19, the end was never
  found. The next line started with the fetch still active, which is an
  underrun: `fault` stayed at 1 and the picture was black.
- From 20 groups to 21 before the end of the fetch, one group more than the
  raster uses stayed in the queue, and every later line showed the dots of 32
  places before. There was no `fault`.

## What changes

`palim_pvga1a_graphics_engine` gives both scanouts the count that it keeps for
the line (`active_groups`), in `rtl/profile256` and in `rtl/scalable`. A line
has one count from beginning to end. With values that do not change inside a
line both counts are the same, so nothing changes.

## What it does not settle

The dots of the line in which the write falls. The data sheet does not say when
a new AC13 takes effect inside a line, and this change does not look for it: it
makes sure that the lines after it are right.

Panning of 8 or more, or odd with 256 colours. The component takes it as a
format that it does not support and stops the picture and the sync while it is
in the register. That is another cause, not changed here (issue #84).

## Checks

`tools/test_panning_inside_line.py` writes the registers in every second line
of two frames, 2 clocks further each time, in modes 0Dh, 12h, 13h and 5Eh, and
in one line of a frame at 24 places of it, in mode 12h. The next frame, with
still values, is compared dot by dot. It runs on both sources, both tops and
the compact build. On the commit before the change the corrected checks fail
and the others pass, with the default build and with the compact one. Two
negative controls put one of the two scanouts back on the live count.

Simulation only: no fit, timing or physical-board claim.
