# Contributing to palimPVGA1A

There is one source for all the machines that use this controller. An
improvement that comes from one core goes in as a change for everybody, or as
an option whose default leaves the existing cores as they were. It never goes
in as a copy for one machine or as an option named after one, and the
component does not depend on any machine, CPU or board.

After any change, run the profile check and the suites it affects, and
`tools/test_options.py` as well if the logic changed. The README has the full
commands under [Testing](README.md#testing).

```sh
python tools/check_profile.py
```

Every file keeps its licence and its authorship. The origin and the hashes of
the sources are in `provenance.json`, `profiles.json`, `monitor-overlay.json`,
`validation/` and `verification/`. A later change gets a dated record of its
own there; the earlier ones are not used to describe it.

RTL, tests and tools are GPL-3.0-or-later. No 80286 core has been used as a
source or as a reference. BIOS images, adapter ROMs, fonts, disks,
manuals and reference executables from elsewhere stay out of the repository.
Keep simulation, fit and timing, and tests on a physical board as separate
claims.
