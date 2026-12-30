# scan_config: the scan setup for board adapters, 28 November 2026

Issue #21. Simulation only: nothing was run on a board, and no fit or timing
was done.

Board adapters, such as an analogue-sync phase adapter or a scaler front end,
need the scan setup the running engine uses. Until now they read it from
internal signals. Every top now has the output `scan_config`, 80 bits, plus
the existing `raster_x`/`raster_y`, `hsync`, `vsync`, `raster_visible`,
`raster_border` and `configured`. No other output changes.

| Bits | Field | Meaning |
| --- | --- | --- |
| 7:0 | CRT00 | Horizontal Total, latched (19-56) |
| 15:8 | CRT01 | Horizontal Display Enable End, latched |
| 23:16 | CRT02 | Start Horizontal Blanking, latched |
| 31:24 | CRT03 | End Horizontal Blanking, latched (bit 7 reserved, reads 0) |
| 39:32 | CRT04 | Start Horizontal Retrace, latched (19-57) |
| 47:40 | CRT05 | End Horizontal Retrace, latched |
| 55:48 | Miscellaneous Output | latched (19-46): bit 0 I/O address, bits 3:2 clock select, bits 7:6 sync polarity |
| 63:56 | PR2 | latched (19-90): bits 4:3 character clock period |
| 69:64 | Clocking Mode | latched (19-51): bit 0 8/9 dots, bit 3 dot clock / 2, bit 5 Screen Off |
| 70 | graphics | 1: the graphics engine is running, 0: the text engine |
| 71 | window | display window of the pixel at `raster_x`/`raster_y`, while configured, before Screen Off and video-enable blanking |
| 72 | border | the engine's border (overscan) at that pixel, before the same blanking (added 2026-11-29) |
| 79:73 | 0 | reserved |

"Latched" means the value the controller took when it configured the running
engine. While `configured` is 0 the fields keep the last configuration.
`window`, `border` and the position change on `pixel_ce_out`. `raster_visible`
is `window` gated by the video enable and Screen Off, and `raster_border` is
`border` gated by `raster_visible`. A scaler that keeps its display-enable
window while the screen is blanked uses `window` and `border`. The live clock selection
remains on `vclk_select` and `pclk_divided`.

## Checks

`tests/scan_config_check.sv`, bound into the authored regression by
`tools/test_scan_config.py`, keeps its own copy of the registers from the host
writes. That copy honours the CRT00-05 write protection (CRT11 bit 7, PR3 bit
5) and the PR5 unlock. At each configuration the latched fields must equal
it. On every pixel enable the window bit and the raster position must equal
the running engine's.
