# Opt-in memory capacity profiles

These profiles extend the project storage and video transport to 512 KiB and
1 MiB. They are a separate, experimental source selection; the PCS86 consumer
pin is unchanged. Since 2026-11-20 the override files carry the same
[build options](options.md) and rewrites as `rtl/profile256`, except
`PR1_ADDRESSING_ONLY`: here PR1 is checked against the installed capacity and
the PR1=1x organizations use raw-MA storage. Since 2026-12-05 the option is
accepted with `MEMORY_BYTES=1048576` only: PR1 is then not checked, the B
apertures accept every PR1[7:6], and a backend may model a smaller memory by
ignoring the upper plane address bits (see [options.md](options.md)). The
default build is unchanged.

The modules were renamed on 20 November 2026 and this page uses the new names.
`verification/rename-20261120.json` lists the old ones, which the records
written before that date (`validation/`, `docs/worklog/`) still use.

| Capacity | `MEMORY_BYTES` | Planar word address bits | Bytes per plane |
| --- | ---: | ---: | ---: |
| 256 KiB | 262144 | 16 | 65536 |
| 512 KiB | 524288 | 17 | 131072 |
| 1 MiB | 1048576 | 18 | 262144 |

Every backend word is 32 bits, one byte from each plane. A display transaction
returns four aligned words, 128 bits. Capacity is an elaboration parameter,
not an OSD control: changing PR1 selects an organization within the installed
capacity and never allocates more memory.

## Source selection and interfaces

Use exactly `profiles.json:sources`, passing `MEMORY_BYTES` to
`palim_pvga1a_video` and to the chosen backend. `ADDR_BITS` derives from it;
do not override it. Invalid capacity/width combinations fail elaboration in
the top and the optional backend. Compile each listed file once: do not add
all of `rtl/profile256` and `rtl/scalable` together. Sixteen parameterized
derivatives override their historical modules; the other 33 sources are shared.
`profiles.json:derivatives` records, for each, the hash of the 256 KiB file at
derivation (`baseline_sha256`), that file's current hash (`base_sha256`) and
the derivative's own hash. Module names remain
compatible; there is no newly introduced CPU or machine motherboard.

The widened paths include host decode, pending CPU requests, CRTC formatting,
text-row cache tags, graphics fetches, pixel-enable response storage, sparse
gather packets and both BRAM ports. Packet addresses and organization masks
are captured at acceptance and retained under backpressure. Pixel clock-enable
pauses cannot discard a response. A reset cancels transactions without clearing
VRAM payload. The consumer must reset its external backend consistently.

The optional `palim_pvga1a_vram_bram` retains byte enables and the same-quad
CPU-write/display-read collision stall. Storage grows with the selected
capacity. It is a simulation/reference backend with Cyclone V M10K hints;
1 MiB of payload alone exceeds the DE10-Nano's on-chip RAM capacity. A board
consumer may connect the normalized interface to SDRAM instead. No larger
PCS86 RBF, EP55 pin assignment, board timing result or resource-saving claim
is supplied by this component change.

## Qualified and deferred layouts

All existing admitted VGA/Paradise 256 KiB layouts remain available in larger
physical allocations, with the original 256 KiB organization wrap. The new
PR1=10/11 organizations admit **byte-planar, word/odd-even and chain4/doubleword
address formats**. CPU PR0A/PR0B selection, read-map and
plane-write masks apply before access. The start-address high bits reach the
display pipeline; quads, row tags and address additions do not silently truncate
to 16 bits. CPU banking and CRT start-address selection remain independent.

Expanded organizations use raw logical MA as the common storage key in every
CPU/display format. Word shares an MA between even/odd host lanes; chain4 uses
the original A1:A0 to select a plane. Their substituted page bits are retained,
so reading through a different format exposes the same bytes, not a second
mode-specific copy. Text cells use raw MA, while fonts remain byte-planar.

The graphics adapter converts CRT MA back into contiguous character-counter
coordinates for its serializer. The gather restores the selected MA permutation
at the backend: two aligned quad reads supply four word-format entries; four
quad reads supply four doubleword entries. Byte and legacy transport retain
their old paths. Format and organization are held throughout a pending packet,
including reset cancellation and changes to live registers. This adds memory
traffic in expanded formats; the native-backend raster tests are not a timing
guarantee for an arbitrary SDRAM consumer.

PR0A/PR0B count 4 KiB pages from the start of the A0000h window: the byte at
A0000h+n is video address n plus the selected offset times 4 KiB. The page sum
of window bits A15:12 and the offset forms video address bits 19:12 (datasheet
19-84: the offset is added to form a 20-bit address). Display start 0 and
PR0A=0 therefore show the bytes written at A0000h, in every organization.

The initial 256 KiB normalized layout remains an FPGA compatibility contract:
a chained byte is at word `{MA1,MA0,MA15-MA2}`, not at MA as in the chip; see
[chain4-banks-20261225.md](chain4-banks-20261225.md).
Expanded word mode requires CRT17[5]=1: the alternate wrap footnote conflicts
with the printed extended table and remains rejected. Mixed CPU chain4 plus
odd/even chaining, PR0 bit6/carry, larger/linear CPU apertures and miscellaneous
timing approximations also remain deferred. In particular, the admitted
A0000-AFFFF aperture with offsets 0..63 does not expose every MA location in
every chained CPU format. The whole allocation is accessible byte-planar; high
display banks outside that chained window are initialized through that path in
the tests. This change does not assert unrestricted 1 MiB chain4 banking or
complete SVGA BIOS compatibility. Oversize PR1 selections remain rejected.

## Evidence and reproduction

The information reference is the Western Digital PVGA1A datasheet, printed
pages 19-87/88 (CPU/CRT MA tables), 19-84/85 (PR banking) and 19-89 (PR1),
[source PDF](https://oummg.com/manual/imgs/ParadisePVGA1A-JK/PVGA1A_Datasheet.pdf).
The table images 19-84/85/87/88 were inspected from the existing local source;
the PDF is not distributed in this repository. Existing MA table RTL is reused
unchanged. No third-party HDL or emulator-derived mapping was introduced.

Run `tools/check_profile.py` to verify the recorded source and test hashes
(the extraction was immutable until the 2026-11-20 re-baseline). Run the capacity suite with:

```text
python tools/test_memory_profiles.py --verilator /path/to/verilator --make /path/to/make --verilator-root /path/to/share/verilator --output build/capacity-tests
```

The suite writes every byte in all four planes before reading any back,
then checks native 128-bit reads at page boundaries. It checks A/B selection,
oversize/unsupported access rejection, high-address backpressure and reset.
It then reads the initialized bytes using word and chain4 through all 64 admitted
PR0 offsets, checking page/lane mappings against an arithmetic reference. The
256 sampled aperture positions per bank include both window ends and all lanes.
Transport tests cover high bits, selected-organization wrap, split responses,
mode changes while pending, pixel-enable stalls, partial reset and unexpected responses.

The full video fixture runs the original 13 text profiles and 12 graphics
frames at each capacity. Additional high-memory frames are written through
real host operations and checked pixel by pixel, with different data from the
low banks, including 64 KiB-per-plane boundary crossing and capacity wrap.
Extended word/doubleword frames cover every display bank, unaligned starts,
allocation wrap and real formatted-host writes. A word-text frame crosses the
allocation end while using independent byte-planar glyph fetches.
No BIOS, font ROM, disk image or game is used. Generated test copies and build
outputs remain outside Git. Results are source-bound; changing an input during
the run invalidates the receipt. Validation status is recorded separately in
`validation/extended-layouts.json` after the suite completes. The original
byte-planar-only receipt remains in `validation/memory-profiles.json` as
historical evidence for commit `2044deb`.

The final byte/word/chain4 matrix passed on unchanged inputs:

| Capacity | Full host-memory test | Text profiles | Graphics frames | Checked graphics pixels |
| --- | --- | ---: | ---: | ---: |
| 256 KiB | Pass | 13 | 12 | 2,384,000 |
| 512 KiB | Pass | 14 | 24 | 4,560,000 |
| 1 MiB | Pass | 14 | 36 | 6,608,000 |

Transport tests also passed for all three capacities. Six valid top/backend
elaborations passed and six invalid capacity/width combinations were rejected.
The expanded profiles each passed 49,152 cross-format host reads, covering all
64 admitted PR0 offsets and the two word read-map pairs. Of the 28 new graphics
frames, four write through the formatted CPU path; the others independently
initialize raw MA through byte-planar writes. The two added text frames cross
the allocation end. Overall: 41 text profiles and 72 graphics frames.
All 50 extraction hashes and the consumer's four protected stable-artifact
hashes remained unchanged. These results qualify the documented simulation
scope, not FPGA resource use, timing closure or complete SVGA compatibility.

The original PCS86 submodule stays at
`b3d3557fc0b6256690cc15db860e36605ba087b6`. CPU 10 MHz, 8080 mode and stable
machine artifacts are unaffected. Adopting a new component revision or changing
a machine's VRAM capacity is a separate consumer integration decision.

## Glyph requests (`video_font`)

`palim_pvga1a_video` (capacity sources) exports `video_font` with `video_valid`:
the request is a glyph read of the text engine. Such a request uses only planes
2 and 3 of the quad and only plane addresses below 64 KiB (character map
select, Sequencer 03h, plus 32 bytes per character). A memory with a long
read latency may answer these requests from a copy of that part of the two
planes, kept up to date by every CPU write; the other bytes of the answer are
ignored. A memory that ignores the output behaves as before.
