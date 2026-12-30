// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Bounded VGA glyph consumer. 7-dot clips bit0; ninth line-graphics replication
// is VGA behavior. Tenth dot is spacing; 10-dot line graphics is unqualified.
// PR3 cursor limits stay 6-bit; values>31 cannot accidentally wrap into a glyph.
module palim_pvga1a_text_pixel(
    input wire pixel_ce,
 input wire [7:0] glyph,character,attribute,
 input wire [3:0] foreground,dot,character_dots,
 input wire [4:0] row,underline_row,
 // combine_rows=1: each displayed line covers a pair of glyph scans, so the
 // underline and cursor-start comparisons accept either scan of the pair.
 input wire combine_rows,
 input wire [5:0] cursor_start,cursor_end,
 input wire cursor_disabled,cursor_match,cursor_on,character_on,blink_enabled,
 input wire line_graphics,special_underline,
 output wire [3:0] color_index,
 output wire cursor_visible,config_supported
);
 assign config_supported=character_dots>=7 && character_dots<=10 && !(character_dots==10 && line_graphics);
 wire underline_row_match=row[4:1]==underline_row[4:1] &&
                          (combine_rows || row[0]==underline_row[0]);
 wire underline=(special_underline?attribute[0]:(attribute & 8'h77)==1) && underline_row_match;
 wire glyph_dot=dot<8?glyph[7-dot]:dot==8 && line_graphics && character>=8'hc0 && character<=8'hdf && glyph[0];
 wire ink=(glyph_dot || underline) && !(blink_enabled && attribute[7] && !character_on);
 assign cursor_visible=config_supported && !cursor_disabled && cursor_on && cursor_match &&
     cursor_start<=cursor_end && {1'b0,row[4:1],row[0] | combine_rows}>=cursor_start &&
     {1'b0,row}<=cursor_end;
 wire [3:0] background=blink_enabled?{1'b0,attribute[6:4]}:attribute[7:4];
 assign color_index=config_supported && dot<character_dots?((cursor_visible || ink)?foreground:background):4'b0;
endmodule
