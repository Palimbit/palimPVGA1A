# Monitor loading and Keen 4

Optional development overlay based on PVGA1A commit
`a2d403cb4472f3f5119d07c7ca57a61de9f60377`. The immutable extraction and
existing capacity profiles remain unchanged. Select the monitor wrapper instead
of the corresponding existing wrapper, and add `palim_pvga1a_monitor_sense.v`.
Do not compile both wrappers with the same module name. The scalable wrapper
preserves its memory parameters; choose its matching scalable dependencies.

The previous threshold of 16 for every channel describes unterminated outputs
in this functional model. It caused the original PCS286 BIOS to load grayscale
DAC entries. Original Keen4 EGA v1.0 then inherited that palette. With a nominal
loaded-RGB profile (threshold32), an isolated CoreMach control loads color
entries and displays the same original startup screen in color. This is a
software observation, not yet physical acceptance or proof of every game's
correctness. CPU, BIOS and game bytes are unchanged.

`MONITOR_LOAD` bits are red/green/blue: 111=color,010=green-only monochrome,
000=unloaded. The model retains active-low comparator sense and the existing
DAC0 test path, independent of pixel mask. Half/quarter-scale thresholds are
nominal board-policy approximations; actual DAC, external comparator, voltage,
tolerance, sampling and settling times remain unqualified. Manufacturer
Brooktree monitor-sense descriptions distinguish terminated and unterminated
RGB lines; they do not identify the RAMDAC fitted to this Olivetti.

Reference document: Brooktree Bt475/477 circuit description, SENSE output,
presented in the [Brooktree Bt475/477 datasheet](https://ardent-tool.com/datasheets/).
Original local PCS286 firmware provides the captured probe values; no firmware
or game bytes are distributed here. Since 20 November 2026 every file carries
the GPL-3.0-or-later header of the component, and the modules have the names
used on this page; `validation/monitor-sense.json` keeps the names and hashes
of its date.

The owner's reports of vibration and repeated bands remain separate. Captured
geometry with synthetic color patterns already passed; neither that nor this
monitor correction proves stable live transitions or physical scanout.

Reproduce the focused regression with Python, Icarus Verilog and Verilator:

```sh
python tools/test_monitor_sense.py --iverilog /path/to/iverilog --vvp /path/to/vvp --verilator /path/to/verilator --verilator-root /path/to/share/verilator --output /path/to/new-output
```

On Windows, add `--ivl-base /path/to/lib/ivl` if required by the local Icarus
installation. The runner verifies baseline and overlay hashes, checks twelve
RGB/green-only/unloaded vectors, rejects the previous unloaded policy for a
color monitor, and elaborates both replacement wrappers. This is simulation
qualification; it does not certify physical video on every consumer. The
PCS286-specific status/raster phase correction belongs to that consumer and
is not part of this shared overlay. Wrapper elaboration uses Verilator because
the existing baseline has forward wire declarations rejected by Icarus.
