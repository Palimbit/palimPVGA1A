# COMPACT_DISPLAY, 22 December 2026

An implementation option of `palim_pvga1a_video` (profile256 sources and the
monitor wrapper of them; `rtl/scalable` does not have it). Default 0: every
source builds the logic it built before. It is not a statement about the
PVGA1A: it changes how the same display path is built for a small FPGA.
Simulation and one fit are reported here; nothing was run on a board.

## What changes with COMPACT_DISPLAY=1

| Part | Default | With the option |
| --- | --- | --- |
| Display fetch | `palim_pvga1a_video_port` and `palim_pvga1a_video_gather`, each with a 128-bit response register and the gather with a 64-bit half | `palim_pvga1a_video_transport`: the same two state machines and one 128-bit register, which the engines read in place |
| Graphics quads | Queue of 8 x 128 bits and three 128-bit stages (forwarded, current, planes) shifted per dot | `palim_pvga1a_graphics_scanout_ram`: each response is written as four 32-bit words on four clock edges into a 64 x 32 RAM, sixteen places for the queue of eight; every dot reads the word that holds it and picks its bits |
| Delays of the graphics engine | Pixel delay 128 x 10 and two one-bit window delays | One RAM 127 x 12 for the raster of the dot and both window bits |
| Text blink | Two 32-bit counters for ratios of 8 and 16 half frames | Counters of the width of the ratio (`COUNT_BITS` of `palim_pvga1a_text_phase`) |
| Mode change | `saved_signature`, a copy of the 270 mode bits the engine was set up with, compared on every clock | `config_moved`: set when the mode bits differ from their value of the clock before, cleared when an engine is set up |

The default scanout, window delays, port and gather stay in the source under
their instance names, with their reset held and no load; synthesis removes
them. Test benches that name `graphics_engine.scanout` keep working with the
default.

`video_rsp_stored` is a new input of `palim_pvga1a_graphics_engine`, ignored
with the default. The transport gives it one clock or more before the
response strobe; the words of a quad are therefore in the RAM before the
first dot that can read them, and no bypass is needed. The random bench
counts the quads shown on the first enable after their response.

## Outputs

Every output of the top is the same on every clock, with one exception.
With the default, a change of the mode registers made after an engine is
set up and undone again before the engine is primed (two pixel enables)
goes unnoticed; with the option the engine is set up again. A host cannot
write a register twice in two dot clocks when the chip runs on its dot
clock.

Inside the graphics engine, `packed_index` is given only at full rate, the
only case in which the attribute controller of the top takes it.

## Checks

```text
python tools/test_compact_display.py --verilator ... --make ... --verilator-root ... --output build/compact --sets default board all --top profile256 monitor
python tools/test_compact_display_random.py --verilator ... --make ... --verilator-root ... --output build/compact-random --rounds 800 --seeds 1 2 3
```

The first runs the authored regression (13 text profiles, 12 graphics
frames, mode changes, register reads) on two copies of the top, one with
the option, and compares every output on every clock. `board` is the option
set of the small Cyclone IV core, `all` adds the remaining implementation
options. With `--top monitor` both copies have `MONITOR_LOAD=0`, the
threshold the regression expects in Input Status 0.

The second, `tests/compact_display_random_tb.sv`, puts the shared raster,
both engines and the fetch path of each setting side by side under random
CRTC values, pixel enables on every clock, every other clock or irregular,
video memory that answers late, and changes of the start address, cursor,
panning, blink, underline and font offsets while running. Some answers are held until the
graphics queue is empty and given near the dot that needs them.

Both tools take `--mutant FILE@@OLD@@NEW` and then require the run to stop
on a difference. The results of this change are in
`verification/compact-display-20261222.json`.

## Not done

- No board run. The fit is the small Cyclone IV core at one seed.
- `rtl/scalable` is unchanged.
- The top level is not in the random bench; its mode-change flag is checked
  by the regression and by mutants of it.
