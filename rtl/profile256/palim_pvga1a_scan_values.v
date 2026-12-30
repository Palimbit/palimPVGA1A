// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// PVGA1A p.19-92: PR3[2] multiplies four scan-address values, not full bytes.
// Six-bit results expose overflow instead of silently truncating to five bits.
// Control bits and raw register readback are not rewritten by this decoder.
module palim_pvga1a_scan_values (
    input wire pixel_ce,
 input wire [199:0] crtc_config,
 input wire [7:0] pr3,
 output wire [5:0] preset,maximum,cursor_start,cursor_end,
 output wire double_scan,cursor_disabled,
 output wire [1:0] cursor_skew
);
 function [5:0] scaled(input [4:0] value,input enabled);
 begin scaled=enabled?{value,1'b0}:{1'b0,value};end
 endfunction
 assign preset=scaled(crtc_config[8*8+:5],pr3[2]);
 assign maximum=scaled(crtc_config[9*8+:5],pr3[2]);
 assign cursor_start=scaled(crtc_config[10*8+:5],pr3[2]);
 assign cursor_end=scaled(crtc_config[11*8+:5],pr3[2]);
 assign double_scan=crtc_config[9*8+7];
 assign cursor_disabled=crtc_config[10*8+5];
 assign cursor_skew=crtc_config[11*8+5+:2];
endmodule
