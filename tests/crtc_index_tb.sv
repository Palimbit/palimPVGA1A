// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// CRT controller address register (PVGA1A 19-55/56): the registers are 00h to
// 18h and bits 7:5 of the address are reserved. An address with any of them at
// 1 names no register: a write there changes nothing and a read answers FFh. The sequence is the one with which the virtual display
// device of Windows 3.1 looks for the registers of the later Paradise chips.
// tools/test_crtc_index.py runs it on the current sources and on the commit
// before the change, where the "corrected" checks fail.
module crtc_index_tb;
 reg clk=0;always #5 clk=~clk;reg reset_n=0;
 reg req_valid=0,req_io=1,req_write=0;reg[19:0]req_addr=0;reg[7:0]req_data=0;
 wire req_ready,rsp_valid,rsp_error,rsp_unclaimed,backend_valid,backend_write,video_valid,video_reserved,configured,fault,hsync,vsync;
 wire[7:0]rsp_data;wire[15:0]backend_addr,video_addr;wire[31:0]backend_wdata;wire[3:0]backend_mask;
 wire[11:0]raster_x;wire[10:0]raster_y;wire raster_visible,pixel_ce_out,raster_border;
 wire[4:0]red,blue;wire[5:0]green;
 wire backend_ready=1,video_ready=1,bridge_idle=1,backend_error=0;reg backend_rsp=0,video_rsp=0;
 wire[31:0]backend_rdata=32'h0;wire[127:0]video_data=128'h0;
 always @(posedge clk)begin backend_rsp<=reset_n&&backend_valid;video_rsp<=reset_n&&video_valid;end
 wire dot_ce=1'b0;wire pclk_divided,crt_irq;wire [1:0] vclk_select;wire monitor_detect=1'b0;wire [79:0] scan_config;wire video_font,ds16_n,sfdbk_n;
`ifdef COMPACT
 palim_pvga1a_video #(.SHARED_RASTER(1),.COMPACT_DISPLAY(1),.COMPACT_HOST(1)) dut(.*);
`else
 palim_pvga1a_video dut(.*);
`endif
 integer failures=0;
 task check(input string name,input bit ok);
  if(ok)$display("PASS %s",name);else begin $display("FAIL %s",name);failures++;end
 endtask
 reg[7:0]got=0;
 task cycle(input bit w,input[19:0]a,input[7:0]d);
  integer timeout;timeout=0;
  @(negedge clk);req_write=w;req_addr=a;req_data=d;req_valid=1;
  while(!req_ready)begin @(negedge clk);if(timeout++==20000)$fatal(1,"host ready timeout addr=%h",a);end
  @(negedge clk);req_valid=0;timeout=0;
  while(!rsp_valid)begin @(negedge clk);if(timeout++==20000)$fatal(1,"host response timeout addr=%h",a);end
  if(rsp_error || rsp_unclaimed)$fatal(1,"host cycle write=%b addr=%h refused",w,a);got=rsp_data;
 endtask
 task put(input[7:0]i,d);cycle(1,20'h3d4,i);cycle(1,20'h3d5,d);endtask
 task get(input[7:0]i);cycle(1,20'h3d4,i);cycle(0,20'h3d5,0);endtask
 // Mode 12h, 640x480.
 reg[7:0]mode[0:24]='{8'h5f,8'h4f,8'h50,8'h02,8'h54,8'h80,8'h0b,8'h3e,8'h00,8'h40,8'h00,8'h00,8'h00,8'h00,8'h00,8'h00,8'hea,8'h0c,8'hdf,8'h28,8'h00,8'he7,8'h04,8'he3,8'hff};
 task load;put(8'h11,8'h0c);for(integer n=0;n<25;n++)put(8'(n),mode[n]);endtask
 bit same;
 task compare;same=1;for(integer n=0;n<25;n++)begin get(8'(n));if(got!==mode[n])begin same=0;$display("  CRT%02h is %h, not %h",n[7:0],got,mode[n]);end end endtask
 bit silent,kept;reg[7:0]found;
 initial begin
  repeat(8)@(negedge clk);reset_n=1;repeat(8)@(negedge clk);
  cycle(1,20'h3c2,8'he3);
  load;compare;check("control: 00-18h read as written",same);
  put(8'h0a,8'h2d);get(8'h0a);check("control: CRT0A takes a write",got==8'h2d);mode[10]=8'h2d;
  cycle(0,20'h3d4,0);check("control: the address register reads the address written",got==8'h0a);
  put(8'h19,8'h55);put(8'h1f,8'h55);compare;check("control: a write to 19h and 1Fh changes nothing",same);
  // Windows 3.1: 29h = 85h, and it reads it back to know if 29h exists.
  put(8'h29,8'h85);get(8'h29);found=got;
  check("corrected: 29h does not keep 85h",found!=8'h85);
  compare;check("corrected: a write to 29h changes nothing",same);load;
  put(8'h34,8'h00);put(8'h35,8'h00);put(8'h34,8'ha6);put(8'h35,8'h30);
  compare;check("corrected: writes to 34h and 35h change nothing",same);load;
  kept=1;silent=1;
  for(integer n=32;n<256;n++)begin put(8'(n),8'(n)^8'h5a);get(8'(n));if(got!=8'hff)silent=0;end
  compare;check("corrected: no write from 20h to FFh changes a register",same);
  check("corrected: every address from 20h to FFh reads FFh",silent);load;
  // A program that saves and restores the address between the two writes.
  cycle(1,20'h3d4,8'h29);cycle(0,20'h3d4,0);found=got;get(8'h0c);cycle(1,20'h3d4,found);cycle(1,20'h3d5,8'h85);
  compare;check("corrected: the address read back after 29h names no register",same);load;
  put(8'h09,8'h4f);get(8'h09);check("control: 09h still takes a write",got==8'h4f);
  if(failures==0)$display("CRTC_INDEX_PASS");else $display("CRTC_INDEX_FAIL %0d",failures);
  $finish;
 end
endmodule
