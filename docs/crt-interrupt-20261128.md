# Vertical retrace interrupt, 28 November 2026

Issue #20. Page numbers are the printed ones (19-xx). The datasheet is not
distributed with this repository. Everything here is simulation: nothing was
run on a board, and no fit or timing was done.

## What the datasheet says

- 19-47, Input Status Register 0 (3C2h): bit 7 "CRT Interrupt Pending or
  Cleared. 0 = Vertical retrace interrupt cleared. 1 = Vertical retrace
  interrupt pending."
- 19-60, Vertical Retrace End (CRT11): bit 5 "Enable Vertical Retrace
  Interrupt. 0 = Enables vertical retrace interrupt. 1 = Disable vertical
  retrace interrupt." Bit 4 "Clear Vertical Retrace Interrupt. 0 = Clears
  vertical retrace interrupt by reseting (writing a 0 to) an internal
  flip-flop. 1 = Vertical retrace interrupt. Sets (writes a 1) an internal
  flip-flop after clearing interrupt, to prepare for next interrupt. The
  flip-flop must be set or it will hold interrupts inactive."
- 19-9, pin 35 IRQ, output: "Programmable processor interrupt request. It is
  enabled via bit 5 in the Vertical Retrace End register. It is active high in
  AT mode and active low in Micro Channel mode. When the end of Vertical
  Display occurs, this signal will transition active, causing the interrupt.
  It will stay latched until CRTC11 bit 4 clears it. In an AT system IRQ is
  not connected, but may be connected if desired."

## What changes

There is no option. Before this change bit 7 always read 0, which the
datasheet does not allow. While CRT11 bit 4 is 0, as the BIOS mode tables
leave it, the flip-flop is held clear and every output is the same as before.
With bit 4 = 1:

- the flip-flop is set at the end of the vertical display. With
  STATUS_FROM_REGISTERS that is the line on which the register count reaches
  the vertical display end. Otherwise the model takes the start of the
  vertical retrace of the running engine (or of the fixed count), because the
  engines give no separate end-of-display signal;
- Input Status 0 bit 7 reads the flip-flop, with or without CRT11 bit 5;
- the new output `crt_irq` is the IRQ pin in AT mode, active high, high while
  the flip-flop is set and CRT11 bit 5 is 0;
- writing CRT11 bit 4 = 0 clears it.

The Micro Channel polarity is not modelled. Whether a board connects the pin is
the board's business; the PCS 286 record does not say (see the integration
notes of that machine).

## Checks

`tests/crt_interrupt_tb.sv`, run by `tools/test_crt_interrupt.py` with
STATUS_FROM_REGISTERS at 1 and at 0. It checks the hold-clear with bit 4 = 0,
the set at the end of the vertical display (exactly VRS-VDE lines before the
retrace start with the register count), the latch across frames, the enable
by bit 5 and the clear. On the previous commit every "corrected" check fails
and every "control" check passes.
