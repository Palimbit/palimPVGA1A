# Chain-4 and doubleword addressing over the 256 KiB (2026-12-25)

A chained CPU access, or a display in doubleword addressing, reached only
64 KiB of the 256 KiB. The four banks of PR0A were the same one, and mode 5Eh
(640x400, 256 colours) started again every 102.4 lines.

## What the data sheet says

PVGA1A, 10/30/90, "Graphics mode RAM addressing", pages 19-87 and 19-88,
column DBL WORD. MA15-MA2 are A15-A2 (CPU) and CA13-CA0 (display) in the four
organizations. The rest depends on PR1 bits 7:6:

| PR1 7:6 | Organization | CPU: MA17 MA16 / MA1 MA0 | Display: MA17 MA16 / MA1 MA0 |
| --- | --- | --- | --- |
| 00 | 256 KiB, IBM VGA | 0 0 / A15 A14 | 0 0 / CA13 CA12 |
| 01 | 256 KiB, PVGA1A | 0 0 / A17 A16 | 0 0 / CA15 CA14 |
| 10 | 512 KiB | - A18 / A17 A16 | - CA16 / CA15 CA14 |
| 11 | 1 MiB | A17 A16 / A19 A18 | CA15 CA14 / CA17 CA16 |

`palim_pvga1a_memory_address` already gave these MA values. The two places
that turn MA into an address of the display memory dropped MA1 and MA0:
`palim_pvga1a_cpu_decode` and `palim_pvga1a_display_address`.

## What changes

- With PR1 bits 7:6 other than 00, MA1 and MA0 are now the two high bits of the
  word address: `{MA1,MA0,MA15-MA2}`. The CPU reaches the 256 KiB through PR0A
  and PR0B, and the display goes on past 64 KiB.
- With 00, the IBM organization, nothing changes: MA1 and MA0 only repeat
  A15-A14, and a chained mode has 64 KiB.
- The capacity sources in `rtl/scalable` had the same fault for 01, and the
  same correction. For 10 and 11 they already kept every bit.
- Mode 13h with 01 changes in one case: a display that starts so high that it
  goes past 64 KiB continues in the next bank, as in the table. Before, it
  returned to the start. With 00 it still returns.
- Planar modes, odd/even format and text do not use these lines.

## What it does not change

The place of a chained byte in the memory of this component is still not the
one of the chip, which uses MA itself as the address. Here four consecutive
doublewords are neighbours, so that one 128-bit read serves sixteen bytes; with
the address of the chip it would take four reads. The difference shows only
when bytes written in one format are read in another without clearing the
memory, for example chain-4 and then one plane at a time. It was already so.

## Cores with their own copy, or an older one

Moving the submodule brings the whole correction. A core that compiles its own
copy of the CPU decoder does not get it that way. **Changing one line in the
copy is not enough and can break mode 13h**: before 7 December 2026 (36391a8) the PR0A/B
adapter kept address bit 17 of the A0000h segment in the sum, so A0000h with
PR0A = 0 gave A17 = 1. Nobody saw it, because the decoder dropped that bit.
With the bit in use and the old adapter, the CPU banks are two places away from
the display: bank 0 is written to the third 64 KiB.

These three modules go together. Their ports are those of the older ones with
other names, so a copy can be replaced by the common files:

| Common module | Older name |
| --- | --- |
| `palim_pvga1a_cpu_decode` | `pvga1a_paradise_cpu_decode` |
| `palim_pvga1a_pr0_address` | `pvga1a_paradise_address` |
| `palim_pvga1a_memory_address` | `pvga1a_paradise_ma` |

The display address (`palim_pvga1a_display_address`) has to change at the same
time, or the CPU and the display stop agreeing.

## Checks

`tools/test_chain4_banks.py` writes and reads the four banks, compares whole
frames of modes 5Eh, 13h and 12h dot by dot with a pattern that does not
repeat, and runs a text frame, on both sources, both tops and the compact
build. On the commit before the change the corrected checks fail, the others
pass and the text frame is the same. Six negative controls break one line each.

Simulation only: no fit, timing or physical-board claim.
