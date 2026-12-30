# Authorship, licenses and references

Copyright (c) 2026 rtzor (Palimbit). Palimbit maintains this component, which
was extracted from the same author's Olivetti PCS86 FPGA project; earlier
private revisions named the holder as "Palimbit contributors" or carried no
notice. It is licensed under GPL-3.0-or-later; the full text is in LICENSE.

No license had been decided for the whole repository during private
development. Until 20 November 2026 some working files carried a
GPL-3.0-or-later identifier and most carried no header; the records of that
time say that the repository-wide license was still to be settled. Nothing was
distributed in that state. On that date the owner set GPL-3.0-or-later, the
first and only license this component has been released under. Dated records
that say "no blanket relicensing" or "unresolved license" describe those
private working files, not the current terms.

| Files | License | Origin |
| --- | --- | --- |
| `rtl/profile256/*` | GPL-3.0-or-later | Original functional implementation, extracted from the Olivetti PCS86 project |
| `rtl/scalable/*`, `rtl/monitor/*` | GPL-3.0-or-later | Capacity and monitor-load variants of the same author's files |
| `tests/*` | GPL-3.0-or-later | Authored tests with generated patterns and glyphs |
| `tools/`, documentation and records | GPL-3.0-or-later | Verification and maintenance support |

There is no third-party code in this repository. Python, Verilator, Icarus
Verilog, compilers and Make are external tools, not bundled here.

"PVGA1A" and "Paradise" name the original part and its maker and are used only
to say what this component models; "Amstrad PC2086" and "Olivetti PCS86/PCS286"
name the machines whose recreations use it. This project is not affiliated with
or endorsed by Paradise Systems, Western Digital, Amstrad or Olivetti. The
behaviour was implemented from public documentation: the RTL comments cite the
Western Digital/Paradise PVGA1A datasheet by printed page (19-46 to 19-95,
among them 19-54, 19-62/63, 19-68/70 and 19-84 to 19-95), the IBM VGA technical
reference and, for the palette interface and the monitor sense, Brooktree
Bt471/476/478 and Bt475/477 descriptions. These are information sources, not
included RTL; the documents keep their own terms and are not distributed here.

Two integration policies follow CoreMach, the same author's PC emulation
project, used as a verified guide where the chip documents are silent; no
CoreMach code is included:

- the built-in Input Status 0 monitor-sense comparator (bit 4 from DAC entry
  0 against a fixed threshold, with explicit monitor loading), which the RTL
  comments call a provisional functional rule. The thresholds are a software
  observation, not an analogue measurement; see `docs/options.md`,
  `docs/monitor-detect-20261128.md` and `doc/keen-monitor-sense.md`. A board
  can supply the real sense pin instead (`MONITOR_DETECT_INPUT`);
- the unclaimed CGA and Hercules ports 3B8h, 3B9h, 3D8h, 3D9h, 3DEh and 3DFh,
  which read FFh and ignore writes, as CoreMach's default port handler does.

The RTL comments describe these policies without naming their source. There is no
clean-room claim. No ROM, font, manual, firmware, disk image or game of any
manufacturer is distributed.

## Custody

The 256 KiB profile began as 48 files copied byte for byte from the Olivetti
PCS86 project; `provenance.json` names the origin revision and build stage and
keeps the hash of each extracted file. Some of those files are frozen generated
forms of authored RTL (pixel enables and memory-inference transformations);
the origin hashes are not a claim that every frozen byte was a separately
tracked file in that revision. The generators stayed in the origin project.

The chain from the extracted files to the current ones is recorded in four
steps:

- `validation/rebaseline-2026-11-20.json`: on 20 November 2026 the owner lifted
  the byte-for-byte rule so that all machine cores share one source. 24 of the
  48 files, the capacity overrides and the monitor wrappers were changed to add
  build options, and one file was added.
- `verification/rename-20261120.json`: the module and file rename and the
  license headers of the same day, with the hash of every file before and
  after. It changes no logic.
- `verification/datasheet-corrections-20261121.json`: the two corrections of
  chip behaviour of 21 November 2026 (PR2 bit 0 and unclaimed memory
  requests), with the hash of every changed file before and after.
- `provenance.json`, `profiles.json` and `monitor-overlay.json`: the current
  hash of every source, checked by the tools.

Records dated before the rename (`validation/`, `docs/worklog/`) use the old
`pcs86_*`, `pvga1a_*` and `vga_*` names and the license wording of their time.
They are kept as written.

Research history, machine register maps, BIOS loading, CPU code, interrupt and
DMA wiring, SDRAM arbitration and board constraints belong to the machine
projects and are not part of this component.
