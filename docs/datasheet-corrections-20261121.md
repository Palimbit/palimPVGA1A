# Two corrections against the datasheet, 21 November 2026

Two behaviours of the controller did not match the Western Digital PVGA1A
datasheet. Both are corrected for every core, without an option, because they
are statements about the chip and not about one machine. Page numbers are the
printed ones (19-xx). The datasheet is not distributed with this repository.

Everything here is simulation. Nothing was run on a board or compared with a
real chip, and no fit or timing was done.

## 1. PR2 bit 0 is not a dot-clock divide

### What the datasheet says

PR2 (3CF index 0C), page 19-90. The register diagram labels bit 0 "Clock to
Horizontal Timing", with "1=HSYNC Timing for 8/9 Dots/Character" and "0=HSYNC
Timing for 16/18 Dots/Character". The text repeats it:

> Bit 0  1 = Set horizontal sync timing for 8/9 dots/character
> 0 = Set horizontal sync timing for 16/18 dots/character

That is all the datasheet says about the bit. The only place that divides the
dot clock is the Sequencer Clocking Mode register, page 19-51:

> Bit 3 Dot Clock Selection 0 = Normal dot clock selected by VCLK0 input
> frequency (640 pixels). 1 = Dot Clock divided by 2 (320/360 pixels).

and the PCLK pin description on page 19-13 agrees: "VCLK0, 1 or 2 is divided by
two in 320/360 pixel display mode to derive PCLK". The character width comes
from Clocking Mode bit 0 and from PR2 bits 4:3 ("Character Clock Period
Control", 19-90). The CRTC horizontal registers on 19-56 and 19-57 count
character clocks and do not mention PR2. Page 19-84 says that "All PR
registers, except for PR1 (1:0), are set to 0 at power on reset", so PR2 bit 0
is 0 in a chip that has just been reset and is running a standard VGA mode.

### What the controller did

The top treated `PR2[0]=0` in text as a second divide by two of the pixel
enable (`extra_divided`). An 80-column mode with PR2 = 00 produced half the
pixel rate and a line twice as long; a 40-column mode produced a quarter. Text
with PR2 bit 0 clear and a character width chosen by PR2 bits 4:3 was reported
as unsupported.

### What it does now

- The pixel enable is divided only by Clocking Mode bit 3. `extra_divided` is
  removed from `palim_pvga1a_video_tick` and from the four tops.
- PR2 bit 0 is stored, read back and decoded as `hsync_clock_16_18` in
  `palim_pvga1a_text_controls`. Nothing consumes it: pixels, character clock,
  blanking and sync are the same for both values.
- The text engine no longer refuses PR2 bits 4:3 when bit 0 is clear.

### What the datasheet does not settle

The datasheet does not say what the horizontal sync output does differently
between the two settings, which clock is meant, or what happens when the bit
disagrees with Clocking Mode bit 3 (for example bit 0 = 0 in an 80-column
mode). The model therefore gives the bit no effect on the sync either. If the
real chip moves or stretches the sync pulse in such a combination, the model
does not show it. This is the smallest reading consistent with the text, not a
measured behaviour.

## 2. Memory cycles the chip does not decode are reported as not claimed

### What the datasheet says

Miscellaneous Output register (3C2 write, 3CC read), pages 19-46 and 19-47.
The diagram labels bit 1 "Enable Video Ram", and the text says:

> Bit 1 System Processor Video RAM Access Enable. 0 = CPU access disabled.
> 1 = CPU access enabled.

Graphics Miscellaneous register (3CF index 06), page 19-70, bits 3:2, "Display
memory map control into the CPU address space":

| Bits 3:2 | Range | Size |
| --- | --- | --- |
| 00 | A0000-BFFFFH | 128 KB |
| 01 | A0000-AFFFFH | 64 KB |
| 10 | B0000-B7FFFH | 32 KB |
| 11 | B8000-BFFFFH | 32 KB |

So with bit 1 of Miscellaneous Output clear, or with an address outside the
selected range, the chip does not take part in the memory cycle.

PR4 bit 4 is a different thing. Page 19-94 names it "Tristate Memory Control":
"1 = Tristates the memory control outputs RAS32N, RAS10N, CAS32N, CAS10N,
OE32N, OE10N, WE3N, WE2N, WE1N, WE0N, and MA (0 : 8). 0 = Normal operation.",
and page 19-11 says of those pins: "For testing purposes, these pins can be
tri-stated by setting Paradise Register PR4(4)=1." It releases the pins that go
to the DRAMs. Nothing says that the chip stops decoding the CPU cycle.

PR1 (19-86 to 19-89) has no enable bit. Bits 7:6 give the memory size. Bits
5:4 select the memory map: 00 is the VGA mapping above, and the other three
values place the first 256 KB, 512 KB or 1024 KB of video memory in the first
megabyte of the CPU address space, where the ranges of the table no longer
describe what the chip decodes.

### What the controller did

The interface has no "selected" output. A memory request with the video RAM
disabled, or outside the range of Graphics Miscellaneous bits 3:2, was not
sent to the memory, but it was answered with `rsp_error=1` and FF, exactly
like a claimed request that failed or that the model cannot serve. A consumer
could not tell "not this chip's cycle" from "this chip's cycle, and something
is wrong".

### What it does now

`palim_pvga1a_video` has a new output, `rsp_unclaimed`. It is 1 together with
`rsp_valid` when the request was a memory request that the chip does not
decode:

- Miscellaneous Output bit 1 is 0, or
- PR1 bits 5:4 are 00 and the address is outside the range selected by
  Graphics Miscellaneous bits 3:2.

For such a response `rsp_error` is 0, the memory backend is not reached and a
write is discarded. `rsp_data` is FF, but that is only a placeholder: the chip
drives nothing in that cycle, and the consumer should take the value from
whatever else is on its bus. The decision is taken from the register values at
the time the request is accepted, in `palim_pvga1a_extension_host`
(`req_memory_claimed`), for the 256 KiB and the capacity sources alike.

Unchanged, and still `rsp_error=1`:

- a claimed request that the model cannot serve (an unsupported PR0/PR1
  combination, the upper half of the 128 KiB range, a mixed memory mode);
- any memory request while PR1 bits 5:4 are not 00 and the video RAM is
  enabled. The model does not implement those maps, so it cannot say which
  addresses the chip would claim, and it keeps answering with an error;
- a claimed request with PR4 bit 4 set. The data such a read returns on the
  real chip is not defined by the datasheet, because the DRAM pins are
  released; the model keeps refusing it rather than inventing a value;
- an error returned by the memory backend.

An I/O request to a port that the controller does not decode still reads FF
without error, as before; `rsp_unclaimed` is not raised for I/O.

### Effect on a core

A core that leaves `rsp_unclaimed` unconnected still compiles. What changes
for it is that those requests no longer return `rsp_error`. A core that used
`rsp_error` on a memory request to detect that the video RAM was disabled or
that the address was outside the window must use `rsp_unclaimed` instead. A
core that decodes the window itself and never sends such requests sees no
change.

### What the datasheet does not settle, or the model does not do

- The data read with PR4 bit 4 set (see above).
- With range 00 the chip claims B0000-BFFFF as well. The model serves only
  A0000-AFFFF there and refuses the rest with an error. That is a limit of the
  model and was not changed.
- Page 19-96 describes the setup ports 46E8H and 102H: with bit 0 of port 102H
  clear the chip "will disregard I/O or memory read / write operations". The
  controller does not model these ports; a core that needs the sleep state has
  to gate the requests itself.
- In AT mode the EMEM pin "enables video memory accesses" (19-8). It is an
  external pin and remains the job of the core.

## Tests

`tests/datasheet_corrections_tb.sv` drives the complete controller and checks
both corrections on its outputs only (`rsp_*`, `pixel_ce_out`, `hsync`):
eleven "corrected" checks and twelve "control" checks.
`tools/test_datasheet_corrections.py` runs it on the current sources, where
all 23 must pass, and on the sources of the commit before the corrections,
where the eleven corrected checks must fail and the twelve control checks must
pass. `tests/option_registers_tb.sv` checks the claim on the host for every
range and both settings of the chip-behaviour options.

The two lockstep jobs of `tools/test_options.py` that compare with commits
older than these corrections write PR2 bit 0 = 1 in the two text profiles of
the regression that used to clear it (11 and 12); the tool's description
explains why. With that one substitution the outputs still match those
commits on every clock.

`verification/datasheet-corrections-20261121.json` lists the changed files
with their hashes before and after, and
`verification/validation-20261121.json` has the results of the run.
