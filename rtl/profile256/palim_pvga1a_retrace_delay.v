// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Compact form of four width-specific consumers: one delay snapshot and four
// validity bits serve all four character widths.
// Outputs equal palim_pvga1a_retrace_delay_single #(.OPT_IN(1)) selected by character_dots.
module palim_pvga1a_retrace_delay(
    input wire pixel_ce,
 input wire clk,reset_n,frame_start,enabled,negative_polarity,
 input wire [11:0] x,start_x,end_x,total_width,input wire [1:0] delay_chars,
 input wire [3:0] character_dots,output wire hsync,config_supported
);
 // All four consumers snapshot the same 2-bit delay. Preserve all four
 // validity histories, including mid-frame width changes and wrapped selection.
 wire [1:0] chosen=2'(character_dots-7);
 reg [1:0] saved_delay=0;reg [3:0] saved_ok=0;
 wire [12:0] margin={1'b0,total_width}-{1'b0,end_x};
 wire common_ok=start_x<end_x && end_x<=total_width;wire [3:0] requested_ok;
 genvar n;generate for(n=0;n<4;n=n+1)begin:widths
  wire [4:0] requested_origin=delay_chars*(n+7);
  assign requested_ok[n]=common_ok && ((|margin[12:5]) || margin[4:0]>=requested_origin);
 end endgenerate
 wire [1:0] active_delay=frame_start?delay_chars:saved_delay;
 wire [3:0] width_selected={2'b0,chosen}+4'd7;
 wire [11:0] origin=active_delay*width_selected;
 wire consumer_ok=reset_n && (frame_start?requested_ok[chosen]:saved_ok[chosen]);
 assign config_supported=character_dots>=7 && character_dots<=10 && consumer_ok;
 always @(posedge clk)if(!reset_n || pixel_ce)begin
  if(!reset_n)begin saved_delay<=0;saved_ok<=0;end
  else if(frame_start)begin saved_delay<=delay_chars;saved_ok<=requested_ok;end
 end
 assign hsync=((reset_n && enabled && consumer_ok && x>=start_x+origin && x<end_x+origin)^negative_polarity);
endmodule
