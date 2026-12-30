# Extended word and chain4 layouts

Objective: extend the 512 KiB/1 MiB profiles without changing PCS86's 256 KiB
pin, CPU frequency, 8080 or stable artifacts. Starting point: component commit
`2044deb4eec14cb85392ab21c03c6f74423a2f75`.

Inputs: unchanged project MA-table RTL; the existing locally preserved PVGA1A
datasheet images, printed 19-84/85/87/88; authored tests from the first profile
commit. The source PDF is an information reference, not redistributed code or
a new asset intake. No firmware, font ROM or game was used.

Documented: the extended tables substitute high CPU/CRT page bits into low
MA positions. Inferred implementation contract: use all raw logical MA bits
as the storage key in expanded organizations, and invert/reapply the CRT
permutation at the graphics serializer/gather boundary. This avoids allocating
independent copies for different formats. Word CPU lane pairing and chain4
plane selection remain independent of MA. Text uses raw cell MA and byte-planar
font addresses. The original 256 KiB normalization is unchanged.

The gather captures format and organization, reassembles word packets from
two quads and doubleword packets from four, handles backpressure and cancels
partial packets on reset. Its controls come from the admitted display
configuration so a live mode write cannot reinterpret queued requests.

Observed during development:

- Cross-format host reads initially exposed the inherited upper odd/even-page
  guard. That guard belongs to the compatibility organization; the expanded
  tables use page bits from the address, not XRN5. Expanded organizations now
  admit both miscellaneous-output bit5 values, preserving the legacy guard.
- Both extended graphics formats passed all 512 KiB banks, crossings and real
  formatted-host writes. The added word-text test then found another old
  byte-only guard in the text engine. Its removal is bounded by the existing
  supported word-wrap case. Focused word-text tests subsequently passed at
  both capacities, including crossing the end of the allocation.
- Final evidence is separately recorded in `validation/extended-layouts.json`;
  earlier incomplete runs are not presented as final source-bound results.

The word wrap footnote (CRT17[5]=0), PR0 high-bit/carry, mixed CPU chain4/odd-even
and larger/linear CPU windows remain excluded. Thus the admitted chained CPU
aperture does not reach every location at every capacity; byte-planar writes
initialize otherwise unreachable high display banks in the independent raster
tests. This is not unrestricted 1 MiB chain4 CPU banking or complete SVGA BIOS
qualification. No original-chip or physical FPGA result is claimed.

The shared MA tables, 48-source extraction and its two original fixtures remain
byte-identical. CPU 10 MHz/8080 and PCS86 stable artifacts are consumer-owned
and untouched. No machine submodule update, new RBF or board resource claim.

Final observed results: all three capacities pass the full-memory, transport
and video suites on unchanged source hashes. There are 41 text profiles,
72 graphics frames and 13,552,000 checked graphics pixels; the expanded
profiles each add 49,152 word/chain4 host read checks. Six valid elaborations
pass and six invalid configurations fail as intended. All 50 extraction hashes,
the original PCS86 pin and four protected stable-artifact hashes match.

Board-specific memory bandwidth, fit/timing and the excluded register
combinations require separate evidence.
