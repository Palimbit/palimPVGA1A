// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Scaler transport only: publish complete horizontal DE spans. VGA blanking
// can end before the raster counter wraps; changing vertical blank at x=0
// then cuts the first/last span. The scaler measures its input width at DE's
// falling edge, so a truncated final span must not become its next width.
// Preserve native blanking separately; added samples carry overscan colour.
module palim_pvga1a_scaler_window (
    input wire pixel_ce,
 input wire clk,reset_n,enabled,horizontal_blank,vertical_blank,vertical_blank_next,wraps,
 output wire visible,padding
);
 reg line_blank=1,was_blank=1;
 wire new_span=was_blank && !horizontal_blank;
 // Keep every native active sample, extending either vertical edge with
 // overscan if an unblanked span straddles the physical counter wrap.
 wire requested_blank=vertical_blank && (!wraps || vertical_blank_next);
 wire span_blank=new_span?requested_blank:line_blank;
 always @(posedge clk) if(!reset_n || pixel_ce) begin
  if(!reset_n || !enabled)begin line_blank<=1;was_blank<=1;end
  else begin
   was_blank<=horizontal_blank;
   if(new_span)line_blank<=requested_blank;
  end
 end
 assign visible=reset_n && enabled && !horizontal_blank && !span_blank;
 assign padding=visible && vertical_blank;
endmodule
