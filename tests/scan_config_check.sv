// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// scan_config check, bound into palim_pvga1a_video_tb. The checker keeps its
// own copy of the registers from the accepted host writes:
// - CRT00-CRT05 at 3?4h/3?5h, ? from Miscellaneous Output bit 0 (19-55),
//   skipped while CRT11 bit 7 or PR3 bit 5 locks them (19-56, 19-57);
// - Miscellaneous Output at 3C2h;
// - Clocking Mode, Sequencer index 01h at 3C4h/3C5h;
// - PR2 and PR3, Graphics index 0Ch/0Dh at 3CEh/3CFh, written while PR5 holds
//   x5h (19-90).
// Each time an engine becomes configured, the latched fields must equal that
// copy and the graphics flag must name the engine. On every pixel enable the
// window and border bits must equal the selected engine's, and the
// controller's raster position must equal the engine's.
module scan_config_check(
 input wire clk,reset_n,req_valid,req_ready,req_io,req_write,input wire [19:0] req_addr,input wire [7:0] req_data,
 input wire configured,pixel_ce_out,input wire [79:0] scan_config,input wire [11:0] raster_x,input wire [10:0] raster_y
);
 reg [7:0] crt[0:31],misc=0,seq_index=0,clocking_mode=0,gc_index=0,pr2=0,pr3=0,pr5=0,crt_index=0;
 integer k,latch_checks=0,latch_errors=0,window_checks=0,window_errors=0,graphics_frames=0,text_frames=0;
 initial for(k=0;k<32;k++)crt[k]=0;
 wire write=req_valid && req_ready && req_io && req_write;
 wire [19:0] crtc_base=misc[0]?20'h3d4:20'h3b4;
 reg old_configured=0,checking=0,old_ce=0;reg [11:0] want_x;reg [10:0] want_y;reg want_window,want_border;
 always @(posedge clk)begin
  if(!reset_n)begin misc<=0;pr5<=0;end
  else if(write)begin
   if(req_addr==20'h3c2)misc<=req_data;
   if(req_addr==20'h3c4)seq_index<=req_data;
   if(req_addr==20'h3c5 && seq_index[2:0]==1)clocking_mode<=req_data;
   if(req_addr==20'h3ce)gc_index<=req_data;
   if(req_addr==20'h3cf)begin
    if(gc_index==8'h0f)pr5<=req_data;
    if(gc_index==8'h0c && pr5[2:0]==5)pr2<=req_data;
    if(gc_index==8'h0d && pr5[2:0]==5)pr3<=req_data;
   end
   if(req_addr==crtc_base)crt_index<=req_data;
   if(req_addr==crtc_base+20'h1 && crt_index<25)
    // CRT03 bit 7 is reserved (19-56) and not stored.
    if(!(crt_index<6 && (crt[17][7] || pr3[5])))crt[crt_index[4:0]]<=crt_index==3?(req_data&8'h7f):req_data;
  end
 end
 // The pixel shown at pixel_ce_out comes from the engine registers of the
 // previous enable.
 always @(negedge clk)begin
  if(configured && !old_configured)begin
   latch_checks++;
   if(scan_config[47:0]!=={crt[5],crt[4],crt[3],crt[2],crt[1],crt[0]} || scan_config[55:48]!==misc ||
      scan_config[63:56]!==pr2 || scan_config[69:64]!==clocking_mode[5:0] || scan_config[79:73]!==0 ||
      scan_config[70]!==palim_pvga1a_video_tb.dut.selected_graphics)begin
    latch_errors++;
    $display("scan_config latch mismatch: got %h crt %h%h%h%h%h%h misc %h pr2 %h clocking_mode %h",scan_config,
     crt[5],crt[4],crt[3],crt[2],crt[1],crt[0],misc,pr2,clocking_mode);
   end
   if(scan_config[70])graphics_frames++;else text_frames++;
  end
  old_configured=configured;
  if(configured && pixel_ce_out && checking)begin
   window_checks++;
   if(scan_config[71]!==want_window || scan_config[72]!==want_border || raster_x!==want_x || raster_y!==want_y)window_errors++;
  end
  checking=configured;
  if(palim_pvga1a_video_tb.dut.pixel_ce)begin
   want_window=(palim_pvga1a_video_tb.dut.selected_graphics?palim_pvga1a_video_tb.dut.g_window:palim_pvga1a_video_tb.dut.t_window) && configured;
   want_border=palim_pvga1a_video_tb.dut.selected_graphics?palim_pvga1a_video_tb.dut.g_border:palim_pvga1a_video_tb.dut.t_border;
   want_x=palim_pvga1a_video_tb.dut.selected_graphics?palim_pvga1a_video_tb.dut.g_x:palim_pvga1a_video_tb.dut.t_x;
   want_y=palim_pvga1a_video_tb.dut.selected_graphics?palim_pvga1a_video_tb.dut.g_y:palim_pvga1a_video_tb.dut.t_y;
  end
 end
 final begin
  $display("%s scan_config latched fields equal the written registers (%0d configurations, %0d text, %0d graphics, %0d wrong)",
   (latch_checks>0 && latch_errors==0 && text_frames>0 && graphics_frames>0)?"PASS":"FAIL",latch_checks,text_frames,graphics_frames,latch_errors);
  $display("%s scan_config window, border and raster position follow the engine (%0d pixel enables, %0d wrong)",
   (window_checks>0 && window_errors==0)?"PASS":"FAIL",window_checks,window_errors);
 end
endmodule
bind palim_pvga1a_video_tb scan_config_check scan(.clk(clk),.reset_n(reset_n),.req_valid(req_valid),.req_ready(req_ready),.req_io(req_io),
 .req_write(req_write),.req_addr(req_addr),.req_data(req_data),.configured(configured),.pixel_ce_out(pixel_ce_out),
 .scan_config(scan_config),.raster_x(raster_x),.raster_y(raster_y));
