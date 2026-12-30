// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Pixel-period check bound into palim_pvga1a_video_tb. The DAC latches one
// pixel per PCLK (19-13), the dot clock divided by two when Clocking Mode bit 3
// is set (19-51), so every output of the controller must hold for the whole
// period from one pixel enable to the next. The regression already checks the
// colour at each enable; this checker compares every later fabric edge of the
// period with that value. "corrected" checks: RGB in text and graphics, with
// and without the divided clock. "control" check: HSYNC, VSYNC and the
// display enable, which were held before. Results print at the end of the run.
module pixel_hold_check(
 input wire clk,configured,pixel_ce_out,raster_visible,hsync,vsync,
 input wire [4:0] red,blue,input wire [5:0] green,
 input wire divided,graphics
);
 integer checked[0:3],moved[0:3],sync_checked=0,sync_moved=0,k;
 reg [15:0] held=0;reg [2:0] held_sync=0;reg holding=0;
 initial for(k=0;k<4;k=k+1)begin checked[k]=0;moved[k]=0;end
 wire [1:0] kind={graphics,divided};
 always @(negedge clk)begin
  if(!configured)holding=0;
  else if(pixel_ce_out)begin held={red,green,blue};held_sync={hsync,vsync,raster_visible};holding=1;end
  else if(holding)begin
   checked[kind]++;if({red,green,blue}!==held && raster_visible)moved[kind]++;
   sync_checked++;if({hsync,vsync,raster_visible}!==held_sync)sync_moved++;
  end
 end
 final begin
  for(k=0;k<4;k=k+1)
   $display("%s corrected: RGB held for the pixel period, %s, %s clock (%0d edges, %0d moved)",
    (checked[k]!=0 && moved[k]==0)?"PASS":"FAIL",k[1]?"graphics":"text",k[0]?"divided":"undivided",checked[k],moved[k]);
  $display("%s control: HSYNC, VSYNC and display enable held for the pixel period (%0d edges, %0d moved)",
   (sync_checked!=0 && sync_moved==0)?"PASS":"FAIL",sync_checked,sync_moved);
 end
endmodule
bind palim_pvga1a_video_tb pixel_hold_check hold(.clk(clk),.configured(configured),.pixel_ce_out(pixel_ce_out),
 .raster_visible(raster_visible),.hsync(hsync),.vsync(vsync),.red(red),.blue(blue),.green(green),
 .divided(dut.saved_clocking[3]),.graphics(dut.selected_graphics));
