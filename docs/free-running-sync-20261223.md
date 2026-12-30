# Syncs that go on through a mode change

`FREE_RUNNING_SYNC=1` on `rtl/monitor/palim_pvga1a_video.v`, with
`STATUS_FROM_REGISTERS=1`. Default 0, and then nothing changes. The other tops
do not have it. Issue 72.

A change of a display register stops the running engine. The next one starts
after 65,535 clocks without changes, once its rows are in, at the next origin
of the register count: up to a frame later. HSYNC and VSYNC came from the
engine alone, so they stopped for that time. On the chip the CRT controller
counts all the time; a monitor that measures the syncs goes black.

With the option, while no engine runs the syncs come from the register count:

- horizontal retrace from character CRT04 to the character whose low five bits
  equal CRT05[4:0], both CRT05[6:5] characters later (19-57);
- vertical retrace as bit 3 of Input Status 1 gives it;
- none with CRT17 bit 7 = 0;
- negative with Miscellaneous Output bits 6 and 7 at 1 (19-47).

The engine's syncs are taken again from the first dot of its display window.
It starts at an origin of the same count, so the change is a step of its own
output delay in one line: 94 dots at most in the regression.

## Checks

Simulation only. `tests/palim_pvga1a_video_tb.sv` passes with the option and
without it. The longest time without an HSYNC edge in that bench, with CRT17
bit 7 = 1, is 1,788 clocks with the option, for a line of 1,600, and 558,298
without it (a line of 1,000).

On the pins of a PCS 286 with BIOS 1.42 the three mode sets of the start-up
left 14.1, 23.6 and 9.3 ms without HSYNC. With the option no line is longer
than 0.06 ms, and that one is the change of the dot clock.

No fit of the component alone and no board test yet. `profiles.json` and the
profile checks do not list the option.
