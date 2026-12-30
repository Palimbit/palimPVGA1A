# palimPVGA1A

A VGA-class video controller for FPGA recreations of PCs of the late 1980s,
written in Verilog and SystemVerilog. It models the Paradise PVGA1A chip and is
used by the Amstrad PC2086 and Olivetti PCS86/PCS286 cores.

**License: [GPL-3.0-or-later](LICENSE).** It is free software, and any core
that includes it has to be distributed with its source under the same terms.

"PVGA1A" is the name of the original Paradise Systems part and is used only to
say what this component models. This project is not affiliated with or
endorsed by Paradise Systems, Western Digital, Amstrad or Olivetti, and it
contains no ROM, font or documentation of theirs.

It was first written inside an Olivetti PCS86 core and later pulled out into
its own project. It does not depend on that core, its CPU or any FPGA board.

## Version

0.1.0

The tag `v0.1.0` of this repository marks the commit of this version. Its RTL is
the one of commit `2bcfbea` of `palimPVGA1A-dev`, the development repository.

## Status

This is a first, experimental release. The modules pass their own simulation
tests. Those tests check the behaviour the author implemented from the
documents listed in [NOTICE.md](NOTICE.md); they are not a comparison against
a real chip, and nothing here claims to be a complete or exact replacement
for one.

Everything in this repository is simulation. Fitting, timing and testing on a
board are the job of the core that uses the controller.

## How it was made

This component was made with generative AI through agentic development: AI coding
agents did the work under the author's direction.

The tests in this repository are the evidence that it works.

## Experimental, no warranty

Treat this as an experimental project for retrocomputing and learning. It is
not ready for production use and is not meant for commercial, industrial or
safety-related designs.

As the GPL says, it comes with no warranty of any kind. If you use it, you do
so at your own risk, and the author accepts no responsibility for the results.

## What it does

The controller takes the video I/O ports and the video memory window of the
PC, and produces pixels and sync. It contains:

- the register sets (miscellaneous output, sequencer, graphics, attribute,
  CRTC and the Paradise extension registers PR0A to PR5) and the palette RAM;
- the planar write logic and the mapping from CPU addresses to the four planes,
  with the Paradise banking registers;
- raster timing, blanking, the text engine (40 and 80 columns, 7 to 10 dots
  per character, cursor, blink, panning) and the graphics engine (planar, CGA
  and 256-colour formats);
- an optional block-RAM video memory for boards that have room for one.

It does not contain a CPU, a BIOS or adapter ROM, a font, the host-bus
adapter, the clock generator or anything that depends on a display or a board:
your core provides those. It is not a complete VGA card. Mode support is
bounded, and each file says in its comments what it accepts and what it
reports as unsupported.

## Using it in a core

The top module is `palim_pvga1a_video`, in
`rtl/profile256/palim_pvga1a_video.v`. It uses a single clock, an active-low
synchronous reset and pixel enables instead of a second clock.
`palim_pvga1a_vram_bram` is the optional block-RAM video memory.

There is one source for all machines. What differs between cores is the list
of files and the parameters:

| Selection | Files to compile | Video memory |
| --- | --- | --- |
| 256 KiB | the 49 files in `provenance.json:sources`, all in `rtl/profile256` | 65,536 words of 32 bits |
| 256, 512 or 1024 KiB | the 49 files in `profiles.json:sources`; `MEMORY_BYTES` on the top and on the memory | 16, 17 or 18 address bits |
| Monitor sense | either list, with the top replaced as `monitor-overlay.json` says, plus `rtl/monitor/palim_pvga1a_monitor_sense.v` | as the list it replaces |

`rtl/scalable` holds sixteen files that replace the file of the same name in
`rtl/profile256` when a core wants more than 256 KiB, and `rtl/monitor` holds
two tops that replace `palim_pvga1a_video`. A replacement has the same module
name as the file it replaces, so compile each listed file once and never both
versions of a module. The order of the files does not matter.

A few things to know before wiring it up:

- A video memory word is 32 bits, one byte per plane. The display port reads
  four words (128 bits) at a time. The CPU port and the display port must
  reach the same memory.
- The host, CPU-memory and display ports use ready/valid handshakes. Hold a
  request until it is accepted.
- Every host request gets a response. `rsp_unclaimed` marks a memory request
  that the chip does not decode: the video RAM is disabled in the
  Miscellaneous Output register, or the address is outside the range selected
  in the Graphics Miscellaneous register. There is no error and `rsp_data` is
  a placeholder; the core decides what its bus reads. `rsp_error` is for a
  request the chip decodes but the model cannot serve.
- The dot clock is divided only by bit 3 of the Sequencer Clocking Mode
  register. PR2 bit 0 does not change the pixel rate.
- The defaults assume a 28.125 MHz clock, from which the 25.175 MHz dot rate
  is made with a pixel enable. `DOT_CLOCK_NUMERATOR` and
  `DOT_CLOCK_DENOMINATOR` set the ratio for another clock.
- RGB, sync and raster position describe the native raster. Scan doubling,
  scalers and on-screen menus belong outside the component.
- Your core owns host-bus adaptation, address decoding, clock generation,
  reset distribution, memory arbitration and pin assignments.

The parameters of the top select chip behaviour (`PR1_ADDRESSING_ONLY`,
`PR0_SEVEN_BIT_OFFSET`, `LOCKED_PR_READABLE`, `RESET_PR5_STATUS`; `TEXT_MDA`
is still accepted but has no effect) and implementation choices
(`SHARED_RASTER`, `SPLIT_ROW_CACHE`, `ROW_CACHE_RAM_STYLE`,
`WINDOW_RAM_DELAY`, `WINDOW_RAM_STYLE`, `COMPACT_DISPLAY`, `REGISTERED_POSITION`,
`PRIME_BOTH_ROW_BANKS`); the macro
`PALIM_PVGA1A_DSP_MULTIPLIERS` asks for embedded multipliers. A core that sets
nothing gets the default behaviour. [docs/options.md](docs/options.md) explains
each option, and [docs/memory-profiles.md](docs/memory-profiles.md) the larger
memories. [doc/keen-monitor-sense.md](doc/keen-monitor-sense.md) describes the
monitor-sense tops, which let a BIOS detect a colour monitor.

A core should pin an exact commit of this repository, for example as a
submodule, and should not mix it with older copies of the same modules.

## Testing

You need Python 3.10 or later, Verilator 5, a C++20 compiler and GNU make. The
tests need no BIOS, font ROM or disk image: patterns and glyphs are made up by
the tests. Development is done on Windows with MSYS2 UCRT64; other platforms
should work but are not tested.

```sh
python tools/check_profile.py
python tools/test_profile.py --verilator /path/to/verilator --make /path/to/make --verilator-root /path/to/share/verilator --output build/regression
python tools/test_options.py --verilator /path/to/verilator --make /path/to/make --verilator-root /path/to/share/verilator --output build/options
python tools/test_datasheet_corrections.py --verilator /path/to/verilator --make /path/to/make --verilator-root /path/to/share/verilator --output build/corrections --capacities
python tools/check_capacity_elaboration.py --verilator /path/to/verilator --verilator-root /path/to/share/verilator --output build/elaboration
python tools/test_memory_profiles.py --verilator /path/to/verilator --make /path/to/make --verilator-root /path/to/share/verilator --output build/capacity
python tools/test_addressing_only_capacity.py --verilator /path/to/verilator --make /path/to/make --verilator-root /path/to/share/verilator --output build/addressing-only
python tools/test_monitor_sense.py --iverilog /path/to/iverilog --vvp /path/to/vvp --verilator /path/to/verilator --verilator-root /path/to/share/verilator --output build/monitor
```

- `check_profile.py` compares every source with its recorded hash. It runs no
  HDL.
- `test_profile.py` runs the 256 KiB regression: 13 text profiles and 12
  graphics frames (2,384,000 pixels checked), CPU readback during display and
  error propagation.
- `test_options.py` runs two designs side by side and compares every output on
  every clock: the default build against the sources of two earlier commits
  (before the options and before the rename), and against the options that must
  not change any output. It also checks that the comparison notices a real
  difference, tests the chip-behaviour options on the registers and runs the
  regression with every option on. The comparisons with earlier commits need
  those commits in the local Git history. Those commits are older than the
  corrections of 21 November 2026, so for them the copy of the regression
  keeps PR2 bit 0 set in the two text profiles that cleared it. They also refuse
  the AC13 values accepted since 25 December 2026, so the copy writes AC13 = 0
  before each change of format.
  Its job `late-memory` runs the regression against a display memory that
  answers 3 to 14 clocks late.
- `test_datasheet_corrections.py` runs 23 checks of the two corrections of
  21 November 2026 on the current sources, and again on the commit before
  them, where the eleven checks of corrected behaviour must fail.
- `test_pins_and_window.py` checks DS16N, SFDBKN, IRQ, VSYNC and the 128 KiB
  window on every kind of top, and on the commit before 24 December 2026, where
  the checks of corrected behaviour must fail.
- `test_chain4_banks.py` checks chain-4 and doubleword addressing over the
  256 KiB, with whole frames of modes 5Eh, 13h, 12h and text, on every kind of
  top, on the commit before 25 December 2026 and with six lines broken.
- `test_panning_inside_line.py` writes AC13 and CRT08 inside the lines of four
  graphics modes and compares the next frame, on every kind of top, on the
  commit before the change and with each scanout broken.
- `test_panning_values.py` writes every kind of AC13 value, and CRT08 bits 6-5
  in text, compares the next frames and counts the HSYNC pulses, on every kind of
  top, on the commit before the change and with four lines broken.
- `check_capacity_elaboration.py` checks that the three memory sizes elaborate
  and that six invalid size and width combinations are refused.
- `test_memory_profiles.py` runs the memory, transport and video tests at 256,
  512 and 1024 KiB.
- `test_addressing_only_capacity.py` runs the capacity sources at 1 MiB with
  `PR1_ADDRESSING_ONLY=1` against a memory of 256, 512 and 1024 KiB, and the
  default build as the control.
- `test_monitor_sense.py` checks the monitor-sense tops; it also needs Icarus
  Verilog.
- `check_icarus_elaboration.py --iverilog /path/to/iverilog --output
  build/icarus` checks that every source selection elaborates in Icarus
  Verilog.
- `test_mode7_mono_emulation.py` takes the Verilator arguments plus
  `--iverilog` and `--vvp`, and checks 80x25 nine-dot text with Attribute
  Mode Control bit 1 (mono emulation) in Verilator and Icarus.
- `test_blanked_mode_change.py` takes the Verilator arguments and changes the
  mode with the screen off, so that the graphics engine starts on a format that
  no mode uses. The text has to come back, and with `STATUS_FROM_REGISTERS=1`
  the vertical retrace of Input Status 1 has to keep its period; with 0 it does
  not, which is the control.
- `test_compact_host.py --iverilog /path/to/iverilog --vvp /path/to/vvp
  --output build/compact-host` runs the default build and `COMPACT_HOST=1`
  side by side under random register traffic, format changes and resets, and
  compares every output on every clock; `--mutants` also checks that 44
  wrong versions of the option are noticed.
- `test_crt05_wrap.py`, `test_crt_interrupt.py`, `test_external_dot.py`,
  `test_monitor_detect.py`, `test_pixel_hold.py`, `test_scan_config.py` and
  `test_status_registers.py` check one feature each. They take the same
  `--verilator`, `--make`, `--verilator-root` and `--output` arguments as
  `test_profile.py`; most also run the commit before the feature and expect
  its corrected checks to fail there.

Each `--output` directory has to be new and, except for the monitor test,
inside `build/`. On Windows, give the path of `verilator_bin.exe`.

## What is and is not covered

- The tests cover the register behaviour the author implemented, CPU access to
  the planes in byte, word and chain-4 formats, the text and graphics raster
  compared pixel by pixel with patterns computed by the tests, the three
  memory sizes and every build option.
- None of the options has been through Quartus or any other synthesis tool in
  this repository. Resource use, timing, the `ramstyle` and `multstyle`
  attributes and the removal of unused logic with `SHARED_RASTER=1` are
  unverified here.
- The monitor comparator thresholds are nominal values, not measurements, and
  the default pixel rate is an approximation of the original clocks.
- Modes and register combinations that the comments mark as unsupported,
  exact memory and analog timing, and behaviour only a real chip could confirm
  are not covered.
- [docs/memory-profiles.md](docs/memory-profiles.md) lists the limits of the
  512 KiB and 1 MiB selections. They are experimental.

`verification/cleanup-20261217.json` has the results of the last full run.

## License

Copyright (c) 2026 rtzor (Palimbit).

palimPVGA1A is released under the
[GNU General Public License, version 3 or later](LICENSE)
(GPL-3.0-or-later). That is the only license it is offered under.

In practice: if you distribute an FPGA core that includes this controller, the
core has to be distributed with its source under compatible terms.

The repository contains no manufacturer ROM, font, manual or disk image.
[NOTICE.md](NOTICE.md) has the references.

## Project history and records

The component was extracted from the Olivetti PCS86 core in October 2026 as a
byte for byte copy of 48 files. `provenance.json` records where each file came
from and its hash at extraction. On 20 November 2026 the differences between
machine cores became build options of this single source;
`validation/rebaseline-2026-11-20.json` lists every file changed then.

Until 20 November 2026 the modules were called `pcs86_*`, `pvga1a_*` and
`vga_*`, after the machine they came from. They were renamed before the first
release and there is no compatibility alias.
`verification/rename-20261120.json` links each old file and hash to the new
one and lists the old and new module names.

On 21 November 2026 two behaviours were corrected against the datasheet for
every core: PR2 bit 0 no longer divides the dot clock, and memory requests the
chip does not decode are reported with `rsp_unclaimed` instead of an error.
[docs/datasheet-corrections-20261121.md](docs/datasheet-corrections-20261121.md)
quotes the datasheet and says what it leaves open;
`verification/datasheet-corrections-20261121.json` lists the changed files.

Records written before 20 November 2026 (`validation/`, `docs/worklog/` and
the history fields of the JSON files) still use the old names and the
placeholder license wording of that time; that is intentional. Some reports
are terse working notes.

Development happens in a private repository, `palimPVGA1A-dev`. The repository
`palimPVGA1A` receives the versions that are released.
