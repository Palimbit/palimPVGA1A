// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Byte-stream consumer for PR4[0], after plane ordering and before RAMDAC.
// Project transport: 16 little-endian bytes per quad. Standard mode repeats
// each byte twice; full-rate mode advances each dot. Caller owns quad supply.
// Identity AC palette/all planes only. This is not a complete 640x480 scanout.
module palim_pvga1a_pixels_256(
    input wire pixel_ce,
 input wire [127:0] quad,input wire [4:0] dot,
 input wire full_rate,active,mode256,identity_palette,all_planes,
 output wire [7:0] dac_index,output wire last_dot,config_supported
);
 wire [3:0] byte_number=full_rate?dot[3:0]:dot[4:1];
 assign config_supported=mode256 && identity_palette && all_planes && (!full_rate || !dot[4]);
 assign dac_index=active && config_supported?quad[byte_number*8+:8]:8'b0;
 assign last_dot=active && config_supported && (full_rate?dot==15:dot==31);
endmodule
