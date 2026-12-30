# Experimental 512 KiB and 1 MiB profiles

Objective: add reusable larger PVGA capacities while preserving the existing
PCS86 256 KiB consumer and stable artifacts. Work started from component commit
`b3d3557fc0b6256690cc15db860e36605ba087b6`.
No machine repository source or submodule pin was edited.

Inputs: the immutable 48-file component and two authored fixtures, existing
project MA-table implementation and its stated limitations, and the locally
preserved manufacturer table images (PVGA1A printed 19-87/88). No ROM, BIOS,
game, manufacturer PDF, external HDL or compiled binary was added.
The original notices and per-file licenses are retained. The component's
existing unresolved blanket-license status is unchanged.

Implementation: sixteen opt-in derivatives preserve the original extraction.
Host/backend, display addresses, row tags and retained packet addresses are
16/17/18 bits for 256/512/1024 KiB. Capacity and width mismatches fail
elaboration. The optional BRAM backend scales its row depth; normalized external
VRAM ports allow a future consumer-owned SDRAM implementation.

The larger organizations admit byte-addressed planar storage end to end.
They retain the original 256 KiB modes, but explicitly reject extended
word/chain4/doubleword storage normalization. Those formats contain page bits
that the legacy compatibility normalization discards; wider arrays alone do
not establish the correct alias mapping. This is an explicit limitation, not
a claim of full enlarged-SVGA BIOS compatibility. Existing PR0 bit6/carry and
linear-aperture exclusions remain.

Observed during development:

- Initial full-memory host write/read tests passed at all three capacities.
- Exploratory raster regressions passed all original frames and the added
  high-memory frames, including bank crossings and allocation wrap.
- Review found that a larger physical allocation must still wrap at the smaller
  selected PR1 organization. The gather now captures an organization mask, and
  the top supplies the admitted configuration while old packets drain, even
  when they are still retained in the pixel-enable bridge.
- The small transport fixture exposed a Windows toolchain issue: the generated
  aggregate C++ rule selected MSYS Python with a Windows path. The runner now
  supplies a normalized Verilator path and its own native Python explicitly.
  Elaboration checks also set the UCRT runtime path. No RTL workaround was made
  for these host-tool failures.
- The new transport test initially waited past its own acceptance edge after
  changing pixel_ce. Settling combinational ready before the wait corrected the
  fixture; the watchdog is retained. This was a testbench scheduling error.
- A pre-final matrix was stopped after the admitted-organization fix. Its
  partial outputs are not used as final evidence. Final runners hash all inputs
  before execution and require them unchanged at close-out.

Final evidence is recorded in `validation/memory-profiles.json`: complete
memory, transport and full-raster results, valid/invalid elaboration cases,
source hashes and the unchanged consumer/stable-artifact checks. There is no
new physical-board test, FPGA fit or cell-count claim. CPU frequency and 8080
mode are outside this component and unchanged in PCS86.

Final observed totals: 39 text profiles, 44 graphics frames and 8,176,000
checked graphics pixels. Full host-memory and transport tests passed for all
three capacities; six valid elaborations passed and six invalid combinations
were rejected. The 50 immutable extraction hashes, original consumer pin and
four protected stable-artifact hashes were verified unchanged. LF attributes
for the new runner/manifest and byte-preserved include fixtures keep recorded
input hashes reproducible across checkouts.

Still open: qualifying the deferred extended storage formats, selecting and
fitting a board backend, and validating a PCS286/PCS386SX bus adapter.
None of those follow automatically from allocating additional VRAM.
