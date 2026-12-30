# Build options of the 256 KiB profile

Every machine core uses the same source files. Differences between machines
are module parameters (and one synthesis macro) whose **defaults reproduce the
behaviour of the component before 2026-11-20**, apart from the two corrections
of 2026-11-21 described under "Changes that apply to every core". A core that
sets nothing gets the same outputs on every clock as before;
`tools/test_options.py` checks this against the previous commit. A core opts in by overriding parameters on
`palim_pvga1a_video`, or on the engines and host if it has its own top.

The options were introduced by merging the adaptations made for a small
Cyclone IV machine core. Simulation results are in
`validation/rebaseline-2026-11-20.json`. No option has a new fit, timing or
physical-board result in this repository.

The modules were renamed on 20 November 2026 and this page uses the new names.
`verification/rename-20261120.json` lists the old ones, which the records
written before that date (`validation/`, `docs/worklog/`) still use.

## Chip behaviour

These change what the modelled chip accepts. The defaults keep the earlier,
stricter policy.

| Parameter | Default | Setting 1 |
| --- | --- | --- |
| `PR1_ADDRESSING_ONLY` | 0: PR1[7:6]=1x is refused because 256 KiB is installed | PR1[7:6] programs the chip address tables and says nothing about the installed DRAM (datasheet 19-86: 256 KiB uses 64Kx4 devices with MA8 unused). All four organizations are decoded for the CPU A and B apertures, the display address formatter and the text row fetch; the 16-bit plane address aliases the unconnected upper bits. |
| `PR0_SEVEN_BIT_OFFSET` | 0: PR0A/B bit 6 and a page sum that carries into video address bit 19 are refused | PR0A/B is the seven-bit field drawn on 19-85; the page sum of window bits A15:12 and the offset forms video address bits 19:12, carry included. The `provisional` diagnostic output still reports both cases. |
| `LOCKED_PR_READABLE` | 0: a locked PR0A..PR4 access returns an error and FF | Locked reads return the stored register; locked writes are still refused and keep the previous value. Video ROMs read PR2 before unlocking. |
| `RESET_PR5_STATUS` | 4'h0 | Value of the PR5 status bits [7:4] at configuration and at reset, for a board with fixed option straps. |
| `TEXT_MDA` | No effect since 2026-12-21 | Kept so that existing instantiations elaborate. Text with AC10[1] (Mono/Color Emulation, 19-73/74) is always accepted and rendered by the palette, underline and blink path; before 2026-12-21 the default 0 reported it unsupported and the raster of the 720x400 monochrome text mode never became configured. |

The capacity profiles in `rtl/scalable` store the PR1=1x organizations by raw
MA, which is a different storage contract from the 256 KiB sources, and by
default they check PR1 against `MEMORY_BYTES`. Since 2026-12-05 they accept
`PR1_ADDRESSING_ONLY=1` with `MEMORY_BYTES=1048576` only (any other size fails
elaboration): the chip then drives its whole MA bus, every PR1[7:6] is decoded
and the B0000h/B8000h apertures accept every PR1[7:6], as in the 256 KiB
sources. The memory actually fitted is the backend's business: a backend that
models 256 or 512 KiB ignores plane address bits 17:16 or 17 on both ports
(datasheet 19-86: MA8 unused, or MA8 as the bank select), so a program that
sizes the memory through PR1 finds what is fitted. The size can therefore be
chosen at run time outside the component. `tools/test_addressing_only_capacity.py`
checks this. All other options are available in both source selections.

## Implementation

These select how the same function is built. `SHARED_RASTER`,
`SPLIT_ROW_CACHE` and `WINDOW_RAM_DELAY` do not change any output of
`palim_pvga1a_video`; the lockstep job `neutral` checks that.

| Parameter | Default | Setting 1 | Trade |
| --- | --- | --- | --- |
| `SHARED_RASTER` | 0: each engine has its own timing, blanking, scaler window and display skew | Both engines take them from one `palim_pvga1a_raster` | Saves one set of raster logic. The engines' own generators stay in the source and are left without loads, so synthesis removes them; hierarchy paths such as `text_engine.timing` are then empty. |
| `SPLIT_ROW_CACHE` | 0: one 1296x52 row cache | Glyph quads (2048x32) and cell metadata (256x20) in two memories with concatenated addresses | Power-of-two memories and no address adder, for devices with small block RAM. |
| `ROW_CACHE_RAM_STYLE` | `"M10K"` | ramstyle string of the row cache in either form | The small-FPGA core uses `"M9K, no_rw_check"`. |
| `WINDOW_RAM_DELAY` | 0: 128-stage flip-flop visibility pipelines | Circular one-bit memories with the same latency and reset mask | Two block RAMs instead of about 260 registers. |
| `WINDOW_RAM_STYLE` | `"M9K"` | ramstyle string used when `WINDOW_RAM_DELAY=1` | |
| `COMPACT_DISPLAY` | 0: request port and odd/even gather with a response register each; graphics quads in a 8x128 queue with three 128-bit stages; pixel, window and border delays apart; 32-bit blink counters; a second copy of the mode registers to notice a change | One fetch transport with one response register (`palim_pvga1a_video_transport`); quads as 32-bit words in one block RAM read per dot, and one delay RAM for raster and windows (`palim_pvga1a_graphics_scanout_ram`); blink counters of the width of their ratios; a flag that the mode registers moved | On the small Cyclone IV core, full fit at seed 1: 1,121 logic elements, 671 registers and 4 M9K fewer. Same outputs on every clock, with the exception below. Does not need `WINDOW_RAM_DELAY`. See [compact-display-20261222.md](compact-display-20261222.md). |
| `REGISTERED_POSITION` | 0: the text engine exports the live raster counters as `out_x`/`out_y` | The coordinates are registered with the cache/dot stage, like DE, border and sync | Changes the text `raster_x`/`raster_y` alignment by one pixel enable; choose it when the consumer needs coordinates for the same pixel as the colour. |
| `PRIME_BOTH_ROW_BANKS` | 0: the text engine is ready after the first row bank is filled | Ready after both banks | Delays the first frame slightly; the second row is always cached before display starts. |
| `DOT_CLOCK_NUMERATOR`, `DOT_CLOCK_DENOMINATOR` | 1007, 1125 | Ratio of 25.175 MHz to the video clock, for `palim_pvga1a_video_tick` | 1007/1125 is the 28.125 MHz clock; 5035/5664 is 28.32 MHz. Text uses one enable per clock. |
| `EXTERNAL_DOT_ENABLE` | 0: the dot clock is made by `palim_pvga1a_video_tick` from the fabric clock | The input `dot_ce` carries one enable per edge of the video clock the board supplies (VCLK0/1/2, chosen by the board from the output `vclk_select`); the component still divides it by two when `pclk_divided` (Clocking Mode bit 3) is set. `DOT_CLOCK_*` are then unused | For a board with its own pixel clock. With the default the input is ignored and every output is unchanged. See [external-dot-enable-20261128.md](external-dot-enable-20261128.md). |
| `STATUS_FROM_REGISTERS` | 0: Input Status 1 (3DAh) follows the running engine, and a fixed 900x449 count while no engine runs | 3DAh bits 0 and 3 come from a free-running count defined by the CRTC registers, the live dot clock (Miscellaneous Output 3:2, Clocking Mode bits 3 and 0, PR2 bits 4:3) and CRT17 bit 2, whether or not an engine accepts the mode; the count restarts at an engine's frame origin when it starts | For BIOSes and programs that time on retrace with modes the engines do not display. See [status-from-registers-20261128.md](status-from-registers-20261128.md). |
| `FREE_RUNNING_SYNC` | 0: HSYNC and VSYNC come from the display engine and stay at 1 while none runs, up to a frame after each change of the display registers | With `STATUS_FROM_REGISTERS`: while no engine runs the syncs come from the count of the CRTC registers (CRT04, CRT05, CRT10, CRT11, off with CRT17 bit 7 = 0, polarities of Miscellaneous Output bits 7:6) | For a monitor that blanks when the syncs stop. Only in `rtl/monitor/palim_pvga1a_video.v`. See [free-running-sync-20261223.md](free-running-sync-20261223.md). |
| `MONITOR_DETECT_INPUT` | 0: Input Status 0 bit 4 comes from the built-in comparator of DAC entry 0 (`MONITOR_LOAD` in the `rtl/monitor` wrappers) | Bit 4 is the input `monitor_detect`, the DA15 sense pin (19-8, 19-47); the board supplies the level, for example with `rtl/monitor/palim_pvga1a_monitor_detect.v` | The comparator models the RAMDAC, sense circuit and monitor, which are board parts. See [monitor-detect-20261128.md](monitor-detect-20261128.md). |
| `COMPACT_HOST` | 0: every register module reads its own registers back, and the top keeps two copies of the display format to see when it changes | The data registers of the CRT controller, sequencer, graphics, extension and attribute controllers and Miscellaneous Output are read back from 256 spare words of the palette memory, and a change of the display format is taken from the register write that makes it. Fewer logic cells, no more memory blocks. Same outputs on every clock, with two differences: no request is taken in the 128 clocks that follow the start of a reset, and a format write that is undone within the two pixels in which an engine is being loaded restarts that engine | For devices short of logic cells. Checked by `tools/test_options.py` job `compact` and `tools/test_compact_host.py`. |

Engine-level items for a core with its own top:

- `half_glyph_scan` (text engine input, honoured only with `SHARED_RASTER=1`):
  one display line per pair of glyph scans from the full cached font, for a
  half-height raster. `palim_pvga1a_video` ties it to zero.
- `shared_raster`, `raster_active_line`, `raster_dots`: the connection to
  `palim_pvga1a_raster`; see the comment in that file for the field order.
- `palim_pvga1a_blanking` has `RUNTIME_SHIFT` and a `multiple_shift`
  input so one instance can serve text and graphics; the engines pass zero.
- `palim_pvga1a_text_pixel` has a `combine_rows` input for the half-height
  mode; zero gives the earlier comparison.

## Synthesis macro

`PALIM_PVGA1A_DSP_MULTIPLIERS`, when defined for the whole project (Quartus:
`set_global_assignment -name VERILOG_MACRO "PALIM_PVGA1A_DSP_MULTIPLIERS=1"`), puts
`(* multstyle = "dsp" *)` on the timing, blanking, text-engine and shared-raster
modules so the character-width products use embedded multipliers. A macro is
used because the attribute sits on the module declaration, where the module's
own parameters are not in scope, and because `multstyle` has no value meaning
"tool default": undefined leaves the declaration exactly as before. It has no
effect in simulation.

## Changes that apply to every core

Two corrections of chip behaviour were made on 2026-11-21, without an option,
because what the real chip does is the same in every machine.
[datasheet-corrections-20261121.md](datasheet-corrections-20261121.md) has the
datasheet wording and the open points.

| Behaviour | Before | Now |
| --- | --- | --- |
| PR2 bit 0 (datasheet 19-90: horizontal sync timing for 8/9 or 16/18 dots per character) | 0 halved the pixel enable in text, in addition to Clocking Mode bit 3; text with PR2[4:3] set and bit 0 clear was unsupported | The pixel enable depends only on Clocking Mode bit 3 (19-51). The bit is stored and decoded and has no effect on pixels or sync. `palim_pvga1a_video_tick` lost its `extra_divided` input. |
| Memory request with Miscellaneous Output bit 1 = 0 (19-47), or outside the range of Graphics Miscellaneous bits 3:2 (19-70) with PR1[5:4]=00 | `rsp_error=1`, FF | New output `rsp_unclaimed=1`, `rsp_error=0`, placeholder FF; the memory is not reached. `palim_pvga1a_extension_host` and `palim_pvga1a_color_host` carry the same output for a core with its own top. |

| CRT05 bits 6:5, horizontal retrace delay (19-57), when the delayed pulse ends past the line total (2026-11-28) | Layout refused: the engines report the mode unsupported (the 40-column BIOS modes, CRT05 A0h) | Both edges are delayed by 0-3 character clocks modulo the line; an edge past the total falls on the next line. Layouts accepted before keep the same outputs. See [crt05-wrap-20261128.md](crt05-wrap-20261128.md). |

| RGB between two pixel enables (2026-11-28) | Changed on the later fabric edges of a pixel period to the next pixel's palette lookup, in text and graphics, with and without the divided dot clock; the value at `pixel_ce_out` was right | Held for the whole period: the DAC latches one pixel per PCLK (19-13, 19-51). Outputs at `pixel_ce_out` are unchanged. See [pixel-hold-20261128.md](pixel-hold-20261128.md). |

| Input Status 0 bit 7 and CRT11 bits 4/5, vertical retrace interrupt (2026-11-28) | Bit 7 always read 0; no interrupt output | The flip-flop is set at the end of the vertical display while CRT11 bit 4 is 1, cleared and held clear while it is 0 (19-60), read as Input Status 0 bit 7 (19-47) and driven on the new output `crt_irq`, active high, while CRT11 bit 5 is 0 (19-9). With CRT11 bit 4 = 0, as the BIOS mode tables leave it, nothing changes. See [crt-interrupt-20261128.md](crt-interrupt-20261128.md). |

| Feature Control (2026-11-28) | Written at 3BAh or 3DAh whatever Miscellaneous Output bit 0; bits 1-0 kept | Written only at the address Miscellaneous Output bit 0 selects (19-46); bits 3, 1 and 0 kept and read at 3CAh (19-49). Bit 3's effect on the VSYNC output came on 2026-12-24. |

| `scan_config` output (2026-11-28) | None: board adapters read internal signals | New 80-bit output with the latched CRT00-CRT05, Miscellaneous Output, PR2 and Clocking Mode, the graphics-engine flag and the display window of the current pixel. Every other output is unchanged. See [scan-config-20261128.md](scan-config-20261128.md). |

| B0000h-BFFFFh with Graphics Miscellaneous bits 3:2 = 00 (2026-12-24) | `rsp_error` | Served, with the address tables of 19-87 and 19-88. |
| End of the vertical display for the interrupt, without `STATUS_FROM_REGISTERS` (2026-12-24) | The start of the vertical retrace stood in for it | The end of the displayed lines (19-9). |
| Feature Control bit 3 (2026-12-24) | No effect | VSYNC is the OR of vertical sync and vertical display enable (19-49). |
| DS16N and SFDBKN (2026-12-24) | None | New outputs `ds16_n` and `sfdbk_n`: PR1 bits 2 and 1 inverted (19-9). See [pins-and-window-20261224.md](pins-and-window-20261224.md) for these four. |
| Chain-4 and doubleword addressing above 64 KiB (2026-12-25) | A CPU bank of PR0A or PR0B, or the display, fell on the first 64 KiB | With PR1 bits 7:6 other than 00 they reach the 256 KiB: MA1 and MA0 of 19-87/88 are kept. With 00 nothing changes. See [chain4-banks-20261225.md](chain4-banks-20261225.md). |
| Panning written inside a line of a graphics mode, AC13 or CRT08 bits 6-5 (2026-12-25) | Could blank the picture, or move it 32 dots, until the next change of the display format | Every line ends with the number of groups it started with, and the lines after the write are right. Values that do not change inside a line: nothing changes. See [panning-inside-line-20261225.md](panning-inside-line-20261225.md). |
| AC13 values that the data sheet does not list, and 2, 4 and 6 at the full dot rate (2026-12-25) | No picture and no sync while the value was in the register | Sync and picture go on. At the full rate 2, 4 and 6 are 1, 2 and 3 pixels, as in the table (19-76). The others use bits 2-0 with eight dots, bits 2-1 with 256 colours, and no shift with nine dots. See [panning-values-20261225.md](panning-values-20261225.md). |
| Byte panning in text, CRT08 bits 6-5 (2026-12-25) | Black picture until the next change of the display format | Every row starts 1 to 3 characters later. See [panning-values-20261225.md](panning-values-20261225.md). |
| CRT controller address with a reserved bit at 1 (2026-12-26) | Bits 7:5 were dropped: 29h was 09h, and a write to it changed the height of the row | It names no register: a write changes nothing, a read answers FFh, as at 19h, and the address reads back as 1Fh. The sheet (19-56) only calls the bits reserved. |

The tops get new ports from time to time: `dot_ce`, `vclk_select`,
`pclk_divided`, `monitor_detect`, `crt_irq` and `scan_config` on 2026-11-28,
`ds16_n` and `sfdbk_n` on 2026-12-24. A core that connects the top by port
name can leave them open. One that uses `.*` has to declare a signal for each
when it takes the version, or name them as unconnected.

`red`, `green` and `blue` are valid at `pixel_ce_out` and hold until the next
one. Compare or sample them there; between enables they are only a held copy
for a continuous DAC output.

A core that relied on `rsp_error` to learn that a memory request was outside
the window, or that expected the halved text rate with PR2 bit 0 clear, has to
change when it takes this version.

The rest of this section lists rewrites with the same outputs, without an
option. The lockstep job `baseline` compares them, inside the complete design,
with the commit before the options.

| File | Change |
| --- | --- |
| `palim_pvga1a_ce_delay_bram.sv` | Warm-up ends at the first wrap of the write position; the second counter is gone. |
| `palim_pvga1a_blanking.v` | The wrapped blanking interval is normalized when it is snapshotted; stored totals and live subtractions are gone. |
| `palim_pvga1a_display_skew.v`, `palim_pvga1a_retrace_delay.v` | One delay snapshot and four validity bits replace four complete per-width consumers. `palim_pvga1a_display_skew_single.v` and `palim_pvga1a_retrace_delay_single.v` remain in the source list as the reference form but are no longer instantiated. |
| `palim_pvga1a_pan_load_serializer.v`, `palim_pvga1a_graphics_scanout.v` | The serializer stores the unshifted quad and indexes it from `load_offset`; the four 32-bit load shifters are gone. |
| `palim_pvga1a_graphics_engine.v` | The paired (129-enable) window and border are the plain ones delayed by one enable. |
| `palim_pvga1a_text_engine.v` | Glyph byte selection is written as a pair select; same byte when `half_glyph_scan` is off. |

Internal instance and register names inside these modules changed. The
instances that tests and constraints are known to reference (`timing`,
`blanking`, `display_shift`, `scaler_window`, `scanout`, `rows`, `planner`)
keep their names and positions. The rename of 20 November 2026 changed module
names only; instance names, and so hierarchy paths, are the same.

## Settings of the small Cyclone IV core

`SHARED_RASTER=1`, `PR1_ADDRESSING_ONLY=1`, `PR0_SEVEN_BIT_OFFSET=1`,
`LOCKED_PR_READABLE=1`, `RESET_PR5_STATUS=4'h4`, `TEXT_MDA=1`,
`REGISTERED_POSITION=1`, `PRIME_BOTH_ROW_BANKS=1`, `SPLIT_ROW_CACHE=1`,
`ROW_CACHE_RAM_STYLE="M9K, no_rw_check"`, `WINDOW_RAM_DELAY=1`,
`WINDOW_RAM_STYLE="M9K"`, macro `PALIM_PVGA1A_DSP_MULTIPLIERS` defined. That core has
its own top and pixel-enable generator; `palim_pvga1a_video_tick` with 5035/5664 is
the equivalent for a 28.32 MHz clock.

## Tests

```text
python tools/test_options.py --verilator /path/to/verilator --make /path/to/make --verilator-root /path/to/share/verilator --output build/options
```

runs seven jobs: `baseline` (defaults against the commit before the options,
lockstep), `rename` (every option enabled on both sides, against the commit
before the rename, lockstep), `neutral` (defaults against the output-neutral
options, lockstep), `compact` (defaults against `COMPACT_HOST=1`, and the same with the external dot enable, the register status and the neutral options on both sides, lockstep; the copy of the regression holds its first reset for 140 clocks),
`control` (a lockstep run that must report a mismatch,
to show that the comparison can fail), `registers`
(`tests/option_registers_tb.sv` with the chip-behaviour options off and on)
and `options` (the authored regression with every option enabled). The job
`reference` compares against an external copy of the profile256 sources given
with `--reference-dir`. For `baseline` and `rename`, whose references are
older than the corrections of 2026-11-21, the copy of the regression writes
PR2 bit 0 = 1 in text profiles 11 and 12.

A status check that must fail on older sources cannot use the 720x400 layout
at 9 dots: before 2026-11-28 Input Status 1 fell back to a fixed 900x449
count, which is that layout, so old and new code agree on it.

`tools/test_datasheet_corrections.py` takes the same arguments and checks the
two corrections on the current sources and on the commit before them.
