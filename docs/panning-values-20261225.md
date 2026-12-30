# Every value of the panning registers keeps the picture (2026-12-25)

Two writes that a program can do at any time took the picture away.

- **AC13, Horizontal Pixel Panning.** A value that the component did not accept
  counted as a display format that it does not support. The engine stopped, and
  with it the picture, HSYNC and VSYNC, until the next valid value (issue #84).
- **CRT08 bits 6-5, Byte Panning, in text.** Any value but 0 stopped the text
  engine at the next frame. The picture was black until the next change of the
  display format, also after writing 0 again (issue #82).

## AC13

The data sheet (PVGA1A, 10/30/90, 19-75 and 19-76) gives the shift for 0-7 with
eight dots, 0-8 with nine, and 0, 2, 4 and 6 with 256 colours.

| Format | Listed | Before | Now |
| --- | --- | --- | --- |
| Nine dots | 0-7: 1-8 dots; 8: none | 9-15 stopped it | 9-15: no shift |
| Eight dots, text and 16 colours | 0-7 | 8-15 stopped it | 8-15: bits 2-0 |
| 256 colours, two dots per pixel (13h) | 0, 2, 4, 6: 0-3 pixels | the others stopped it | bits 2-1 |
| 256 colours at the full rate (5Eh) | 0, 2, 4, 6: 0-3 pixels | all but 0 stopped it | bits 2-1 |

2, 4 and 6 at the full rate are in the table, so that row is a correction. For
the values that are not in it, the shift is a choice: the simplest one that
keeps the listed values. What the chip does with them has to be measured. The
register belongs to the attribute controller and the sync comes from the CRT
controller, so nothing suggests that the chip stops.

AC13 = 8 with eight dots is the likeliest one in practice: it is the value of
text with nine dots, and it stays there if a program changes the character
width and nothing else.

In text, a shift of a whole cell or more (7 with cells of seven dots) is no
shift.

## Byte panning in text

The planner of the text rows adds bits 6-5 to the first character of every row.
They are taken once a frame, in the vertical blanking, like the start address.
The cursor stays with its character.

The data sheet (19-58) describes the field for modes "programmed as multiple
shift modes" and does not say what it does in the others. Here it works in text
as in the graphics modes of this component. With a split screen it also moves
the lower part, with AC10 bit 5 at 1 too: the sheet says of that bit only that
it disables the PEL Panning Register (19-74). Neither has been measured.

## When the engine takes a new format

A program changes the display format with many writes, and the engine starts
65,536 clocks after the last one that matters. While AC13 held a value that was
not accepted, the format was not either, so the write of AC13 could be that last
one. Now it is not: after text with nine dots (AC13 = 8), mode 13h starts with
the write of AC10 and not with the write of AC13, 118 clocks earlier in the
regression of the component.

That is the only difference found between this source and the two old commits
that `tools/test_options.py` compares it with. For those two jobs the copy of the
regression now writes AC13 = 0 before each change of format, and every output is
equal on every clock again.

## What does not change

The values that already worked give the same picture. Other CRT controller
values that the text planner does not support still stop it. No port, parameter
or file of the component changes.

`palim_pvga1a_attribute_regs` and `palim_pvga1a_color_host` accept every value
only with `GRAPHICS_PANNING` and `TEXT_PANNING`, which the tops set. With their
default, 0, they are as before.

## Checks

`tools/test_panning_values.py` writes the values while the picture is shown and
compares the next frames dot by dot, in modes 0Dh, 12h, 13h, 5Eh and in text of
eight and nine dots, with the cursor and with a split screen. It also counts the
HSYNC pulses between vertical retraces. It runs on both sources, both tops and
the compact build. On the commit before the change the corrected checks fail
and the others pass, with the default build and with the compact one. Four
negative controls break one line each.

Simulation only: no fit, timing or physical-board claim.
