// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// PVGA1A 19-90 PR2. Logical clock signals only: never switch a fabric clock.
// PR2[0] is "Clock to Horizontal Timing" (19-90): it sets the horizontal sync
// timing for 8/9 (1) or 16/18 (0) dots per character. It is decoded here as
// hsync_clock_16_18 and has no consumer: the datasheet gives it no effect on
// the dot clock, the character clock or the pixels, and does not say what the
// sync output does differently. See docs/datasheet-corrections-20261121.md.
// CNF3=0 holds the internal mux selection until reset; external CS2 remains 0.
// M24/6845 are decoded, not implemented by the VGA text consumer.
module palim_pvga1a_text_controls(
    input wire pixel_ce,
 input wire clk,reset_n,cnf3,
 input wire [7:0] pr2,miscellaneous_output,attribute,
 input wire [5:0] clocking_mode,
 output wire [3:0] character_dots,
 output wire font_plane3,special_underline,vga_supported,hsync_clock_16_18,
 output wire external_clock_bit,
 output wire [1:0] internal_clock_select
);
 reg [1:0] selected=0;
 always @(posedge clk) if(!reset_n || pixel_ce)if(!reset_n)selected<=0;else if(cnf3)selected<=miscellaneous_output[3:2];
 assign internal_clock_select=selected;
 assign external_clock_bit=cnf3 && pr2[1];
 assign font_plane3=pr2[5] && (!pr2[2] || attribute[4]);
 assign special_underline=pr2[2];
 assign character_dots=pr2[4:3]==0?(clocking_mode[0]?4'd8:4'd9):pr2[4:3]==1?4'd7:pr2[4:3]==2?4'd9:4'd10;
 assign hsync_clock_16_18=!pr2[0];
 assign vga_supported=!pr2[7] && !pr2[6];
endmodule
