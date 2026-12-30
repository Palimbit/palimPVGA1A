# Pins and memory window, 24 December 2026

Issues #7, #40, #43 and #53. Page numbers are the printed ones (19-xx). The
datasheet is not distributed with this repository. Everything here is
simulation: nothing was run on a board, and no fit or timing was done.

## DS16N and SFDBKN

19-9: in AT mode DS16N (pin 8) and SFDBKN (pin 10) are active low, the
inverted bits 2 (16-bit video memory) and 1 (16-bit BIOS ROM) of PR1 (19-89).
The board makes -MEMCS16 with them and the address (figure 19, 19-101).

New outputs `ds16_n` and `sfdbk_n` in the four tops. A core that connects the
top by port name needs no change. The Micro Channel function of both pins is
not modelled.

## The 128 KiB window

19-70: Graphics Miscellaneous bits 3:2 = 00 map A0000h-BFFFFh. The model
answered B0000h-BFFFFh with `rsp_error`; it now serves them with the address
tables of 19-87 and 19-88:

- byte format, 256 KiB: MA15-0 are A15-0, so B0000h reaches the bytes of
  A0000h; with 512 KiB or 1 MiB address bit 16 is MA16;
- odd/even format, 256 KiB: MA0 is A16, so A0000h uses the even words and
  B0000h the odd ones;
- chain 4, 256 KiB: A16 is not used in the IBM organization (PR1 bits 7:6 = 00).

PR0A and PR0B are added to the address as in the lower half. A reading:
address bit 15 selects between them in both halves when PR1 bit 3 is 1; 19-84
gives the two 32 KiB windows for A0000h-AFFFFh only.

One case that was already served changes with the same table: in this window,
in odd/even format, a page offset of PR0A or PR0B that sets A16 now selects
the odd words. Before, that bit was dropped. The other windows are unchanged.

## The interrupt at the end of the display

19-9: IRQ goes active "when the end of Vertical Display occurs". With
`STATUS_FROM_REGISTERS=1` it did. Without it the start of the vertical retrace
stood in for it. Now the line count of the running engine, against CRT12 and
CRT07 bits 1 and 6, gives the end of the display, and the fixed 900x449 count
gives it while no engine runs. This moves `crt_irq` and Input Status 0 bit 7
earlier in the default build: 12 lines in the 720x400 text mode. Nothing
changes for a program that leaves CRT11 bit 4 at 0, as the BIOS tables do.

## Feature Control bit 3

19-49: "1 = Vertical sync output is the logical OR of vertical sync and
vertical display enable." The bit was kept without an effect; `vsync` now
follows it. The sheet does not say on which side of the polarity the OR is. A
reading: before it, so `vsync` is at the active level of Miscellaneous Output
bit 7 in both. The sheet asks for 0 in this bit, and 0 changes nothing.

## Lint

The port `raster` of `palim_pvga1a_raster` is `raster_out`, because Verilator
reported VARHIDDEN against the instance of the same name (issue #50). A core
that instantiates that module itself has to rename the connection.

## Check

```text
python tools/test_pins_and_window.py --verilator ... --make ... --verilator-root ... --output build/pins
```

runs `tests/pins_and_window_tb.sv` on the 256 KiB, capacity and monitor tops,
and on the commit before the change, where every "corrected" check must fail.
