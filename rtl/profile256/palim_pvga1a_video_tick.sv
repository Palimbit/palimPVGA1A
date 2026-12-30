// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Pixel enables in the consumer's video clock domain; no fabric clock mux.
// clock_select 0 produces NUMERATOR/DENOMINATOR of clk, exact on average;
// any other selection produces one enable per clk. The defaults give
// 25.175 MHz from a 28.125 MHz clock, whose text rate is 28.125 MHz, not
// the 28.322 MHz of the original clock; the approximation is explicit.
// A 28.32 MHz clock uses NUMERATOR=5035, DENOMINATOR=5664.
// divided is the only divide of the dot clock: Sequencer Clocking Mode bit 3
// (PVGA1A 19-51, and PCLK on 19-13). PR2 bit 0 is not a divide.
module palim_pvga1a_video_tick #(parameter integer NUMERATOR=1007,parameter integer DENOMINATOR=1125) (
 input wire clk,reset_n,input wire [1:0] clock_select,input wire divided,
 output wire pixel_ce
);
 // The phase stays below 2*DENOMINATOR; its width allows 4*DENOMINATOR
 // (13 bits for the defaults).
 localparam integer W=$clog2(4*DENOMINATOR+1);
 reg [W-1:0] phase=0;
 reg [2:0] previous=0;
 wire [W-1:0] numerator=clock_select==0?W'(NUMERATOR):W'(DENOMINATOR);
 wire [W-1:0] denominator=divided?W'(2*DENOMINATOR):W'(DENOMINATOR);
 wire [W:0] sum={1'b0,phase}+{1'b0,numerator};
 assign pixel_ce=reset_n && sum>={1'b0,denominator};
 always @(posedge clk)begin
  if(!reset_n)begin phase<=0;previous<=0;end
  else begin
   previous<={clock_select,divided};
   if(previous!={clock_select,divided})phase<=0;
   else phase<=pixel_ce?sum-denominator:sum;
  end
 end
endmodule
