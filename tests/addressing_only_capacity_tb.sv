// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// PR1_ADDRESSING_ONLY on the capacity sources (rtl/scalable, MEMORY_BYTES =
// 1048576): PR1[7:6] programs the address tables only (PVGA1A 19-86, 19-89) and
// the memory behind the backend may be smaller than the organization PR1 names.
// The bench memory connects INSTALLED_BITS plane address bits (16, 17 or 18:
// 256, 512 or 1024 KiB) and ignores the others, on both ports.
// AO=0 is the control: the default build still refuses the B aperture while
// PR1[7:6] is not 00. Authored register values; no firmware, font or media.
module addressing_only_capacity_tb #(parameter AO=1,parameter INSTALLED_BITS=18);
 localparam MEMORY_BYTES=1048576,AW=18;
 reg clk=0;always #5 clk=~clk;reg reset_n=0;
 reg req_valid=0,req_io=1,req_write=0;reg[19:0]req_addr=0;reg[7:0]req_data=0;
 wire req_ready,rsp_valid,rsp_error,rsp_unclaimed,backend_valid,backend_write,video_valid,video_reserved,configured,fault,hsync,vsync;
 wire[7:0]rsp_data;wire[AW-1:0]backend_addr,video_addr;wire[31:0]backend_wdata;wire[3:0]backend_mask;
 wire[11:0]raster_x;wire[10:0]raster_y;wire raster_visible,pixel_ce_out,raster_border;
 wire[4:0]red,blue;wire[5:0]green;
 reg backend_rsp=0,video_rsp=0;reg[31:0]backend_rdata=0;reg[127:0]video_data=0;
 wire backend_error=0;
 reg busy=0,saved_cpu=0,saved_write=0;reg[AW-1:0]saved_addr=0,last_addr=0;reg[31:0]saved_data=0;reg[3:0]saved_mask=0;integer delay_cycles=0;
 wire bridge_idle=!busy,backend_ready=!busy && !video_valid && !video_reserved,video_ready=!busy;
 wire video_font;
 // Inputs and outputs of the main line: internal dot clock, no monitor sense.
 wire dot_ce=1'b0,pclk_divided,crt_irq;wire [1:0] vclk_select;wire monitor_detect=1'b0;wire [79:0] scan_config;wire ds16_n,sfdbk_n;
 palim_pvga1a_video #(.MEMORY_BYTES(MEMORY_BYTES),.PR1_ADDRESSING_ONLY(AO)) dut(.*);
 // The installed DRAM: the plane address bits above INSTALLED_BITS are not connected.
 localparam [AW-1:0] CONNECTED=(1<<INSTALLED_BITS)-1;
 reg[31:0]ram[0:(1<<AW)-1];integer backend_accepts=0;
 always @(posedge clk)begin
  backend_rsp<=0;video_rsp<=0;
  if(!reset_n)busy<=0;
  else if(!busy)begin
   if(video_valid && video_ready)begin busy<=1;saved_cpu<=0;saved_addr<=video_addr & CONNECTED;delay_cycles<=3;end
   else if(backend_valid && backend_ready)begin
    busy<=1;saved_cpu<=1;saved_addr<=backend_addr & CONNECTED;last_addr<=backend_addr;saved_write<=backend_write;saved_data<=backend_wdata;saved_mask<=backend_mask;delay_cycles<=2;
    backend_accepts<=backend_accepts+1;
   end
  end else if(delay_cycles!=0)delay_cycles<=delay_cycles-1;
  else begin
   busy<=0;
   if(saved_cpu)begin
    backend_rsp<=1;backend_rdata<=ram[saved_addr];
    if(saved_write)for(integer n=0;n<4;n++)if(saved_mask[n])ram[saved_addr][n*8+:8]<=saved_data[n*8+:8];
   end else begin video_rsp<=1;for(integer n=0;n<4;n++)video_data[n*32+:32]<=ram[(saved_addr+AW'(n)) & CONNECTED];end
  end
 end
 integer failures=0,checks=0;
 task check(input string name,input bit ok);
  checks++;
  if(ok)$display("PASS %s",name);else begin $display("FAIL %s",name);failures++;end
  $fflush();
 endtask
 reg got_error=0,got_unclaimed=0;reg[7:0]got_data=0;
 task cycle(input bit io,w,input[19:0]a,input[7:0]d);
  integer timeout;
  timeout=0;
  @(negedge clk);req_io=io;req_write=w;req_addr=a;req_data=d;req_valid=1;
  while(!req_ready)begin @(negedge clk);if(timeout++==20000)$fatal(1,"host ready timeout addr=%h",a);end
  @(negedge clk);req_valid=0;timeout=0;
  while(!rsp_valid)begin @(negedge clk);if(timeout++==20000)$fatal(1,"host response timeout addr=%h",a);end
  got_error=rsp_error;got_unclaimed=rsp_unclaimed;got_data=rsp_data;
  @(negedge clk);
 endtask
 task io_write(input[19:0]a,input[7:0]d);
  cycle(1,1,a,d);if(got_error)$fatal(1,"register write %h failed",a);
 endtask
 task graphics(input[7:0]index,value);io_write(20'h3ce,index);io_write(20'h3cf,value);endtask
 task sequencer(input[7:0]index,value);io_write(20'h3c4,index);io_write(20'h3c5,value);endtask
 // Byte-planar access through A0000h-AFFFFh, all four maps written, map 0 read.
 task planar_window;
  sequencer(8'h04,8'h06);graphics(8'h06,8'h05);graphics(8'h05,8'h00);graphics(8'h04,8'h00);
 endtask
 // Odd/even access through B8000h-BFFFFh, as in a colour text mode.
 task text_window;
  sequencer(8'h04,8'h02);graphics(8'h06,8'h0e);graphics(8'h05,8'h10);graphics(8'h04,8'h00);
 endtask
 // The four PR0A offsets used below select plane addresses 64 KiB apart with
 // PR1[7:6]=11 (byte format, MA = modified address bits 17:0).
 reg[7:0]seen[0:3];
 task probe(input[7:0]pr1);
  graphics(8'h0b,pr1);
  for(integer n=0;n<4;n++)begin graphics(8'h09,8'(n*16));cycle(0,1,20'ha0123,8'h51+8'(n));if(got_error)$fatal(1,"probe write refused");end
  for(integer n=0;n<4;n++)begin graphics(8'h09,8'(n*16));cycle(0,0,20'ha0123,8'h00);if(got_error)$fatal(1,"probe read refused");seen[n]=got_data;end
  graphics(8'h09,8'h00);
 endtask
 reg[7:0]organization;
 initial begin
  for(integer n=0;n<(1<<AW);n++)ram[n]=0;
  repeat(4)@(negedge clk);reset_n=1;repeat(4)@(negedge clk);
  io_write(20'h3c2,8'h63);
  sequencer(8'h00,8'h03);sequencer(8'h01,8'h01);sequencer(8'h02,8'h0f);
  graphics(8'h0f,8'h05);graphics(8'h00,8'h00);graphics(8'h01,8'h00);graphics(8'h03,8'h00);graphics(8'h08,8'hff);
  graphics(8'h09,8'h00);graphics(8'h0a,8'h00);
  // B aperture under each organization.
  text_window;
  for(integer n=0;n<4;n++)begin
   organization=8'(n<<6);
   graphics(8'h0b,organization);
   cycle(0,1,20'hb8246,8'h30+8'(n));
   if(AO!=0 || n==0)begin
    check($sformatf("B8000h write accepted with PR1=%02h",organization),!got_error && !got_unclaimed && last_addr==18'h0246);
    cycle(0,0,20'hb8246,8'h00);
    check($sformatf("B8000h read back with PR1=%02h",organization),!got_error && got_data==8'h30+8'(n));
   end else
    check($sformatf("control: B8000h refused with PR1=%02h in the default build",organization),got_error);
  end
  graphics(8'h0b,8'h00);cycle(0,0,20'hb8246,8'h00);
  check("B8000h byte is the same storage under PR1=00",!got_error && got_data==(AO!=0?8'h33:8'h30));
  // Size probe as a program would do it: the organization of 1024 KiB, then of 512 KiB.
  planar_window;
  probe(8'hc0);
  if(INSTALLED_BITS==18)
   check("1024 KiB installed: four distinct 64 KiB pages",seen[0]==8'h51 && seen[1]==8'h52 && seen[2]==8'h53 && seen[3]==8'h54);
  else if(INSTALLED_BITS==17)
   check("512 KiB installed: plane address bit 17 not connected",seen[0]==8'h53 && seen[1]==8'h54 && seen[2]==8'h53 && seen[3]==8'h54);
  else
   check("256 KiB installed: plane address bits 17:16 not connected",seen[0]==8'h54 && seen[1]==8'h54 && seen[2]==8'h54 && seen[3]==8'h54);
  probe(8'h80);
  if(INSTALLED_BITS>=17)
   check("512 KiB organization: two distinct 64 KiB pages",seen[0]==8'h53 && seen[1]==8'h54 && seen[2]==8'h53 && seen[3]==8'h54);
  else
   check("512 KiB organization on 256 KiB: one page",seen[0]==8'h54 && seen[1]==8'h54 && seen[2]==8'h54 && seen[3]==8'h54);
  if(fault)begin $display("FAIL transport fault");failures++;end
  if(failures!=0)$fatal(1,"%0d of %0d checks failed",failures,checks);
  $display("PASS addressing-only capacity AO=%0d installed_bits=%0d: %0d checks",AO,INSTALLED_BITS,checks);
  $finish;
 end
endmodule
