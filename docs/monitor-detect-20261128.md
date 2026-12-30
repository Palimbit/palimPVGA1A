# Monitor sense input and Feature Control, 28 November 2026

Issue #10. Page numbers are the printed ones (19-xx). The datasheet is not
distributed with this repository. Everything here is simulation: nothing was
run on a board, and no fit or timing was done.

## What the datasheet says

- 19-8, pins DA15-DA0: "DA15 is used to help determine the monitor type, and
  can be read at port 3C2H bit 4. A logic 0 or logic 1 on DA15 places a logic 0
  or logic 1 into bit 4 of the Input Status Register 0." Note: "DA15 signal is
  multiplexed with data bit 15 and CRT monitor sense input for auto monitor
  detection. Refer to technical brief on auto monitor detection circuit."
- 19-47, Input Status Register 0, bit 4 "Monitor Detection. DA15 monitor
  status (pin 20) is sampled and can be read from this bit."
- 19-46: Feature Control is read at 3CAh and written at 3?Ah, where ? is B or
  D as Miscellaneous Output bit 0 selects.
- 19-49, Feature Control: bits 7-4 and 2 reserved; bit 3 "Normal Vertical
  Sync. This bit should always be zero. 0 = Normal vertical sync enabled. 1 =
  Vertical sync output is the logical OR of vertical sync and vertical display
  enable."; bits 1 and 0 "Read and write bits". The datasheet names no FC
  output pins.

The technical brief on the auto monitor detection circuit is not in the
library. Neither are the data sheets of the boards' RAMDACs (IMS G171 on the
PCS 286, ADV471 on the PCS 86). The comparison of the DAC output with a
threshold is the RAMDAC's, the sense circuit's and the monitor's, not the
PVGA1A's.

## What changes

- New option `MONITOR_DETECT_INPUT` (default 0) and a new input
  `monitor_detect` on every top. With 1, Input Status 0 bit 4 is the input.
  With 0, the built-in comparator gives bit 4 as before, cycle for cycle (the
  `MONITOR_LOAD` comparator in `rtl/monitor`, the fixed threshold 16 in
  `rtl/profile256` and `rtl/scalable`).
- `rtl/monitor/palim_pvga1a_monitor_detect.v`, a board-side adapter. It
  follows the CPU writes of DAC entry 0 on the controller's bus, compares them
  with `palim_pvga1a_monitor_sense` for a `MONITOR_LOAD`, and drives
  `monitor_detect`. With the same load it gives the same bit 4 as the built-in
  comparator.
- Feature Control: written only at the address Miscellaneous Output bit 0
  selects (a write to the other one is ignored); bits 3, 1 and 0 are kept and
  read at 3CAh. There is no option: the BIOS writes 3DAh in colour mode with
  bit 3 clear, which gives the same outputs as before. The effect of bit 3 on
  the VSYNC output is not modelled.

## Checks

`tests/monitor_detect_tb.sv`, run by `tools/test_monitor_detect.py`, drives
three controllers with one stimulus: the pin, the default comparator, and the
adapter driving the pin. It checks bit 4 against the pin with DAC entry 0
black and white, the unchanged default comparator, the adapter against the
comparator over a sweep of DAC values, and Feature Control in colour and
monochrome modes. On the previous commit every "corrected" check fails and
every "control" check passes.
