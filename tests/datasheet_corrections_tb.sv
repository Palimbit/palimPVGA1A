// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Checks of the two corrections of 2026-11-21 on the complete controller; see
// docs/datasheet-corrections-20261121.md. Every check prints PASS or FAIL with
// its name and the run fails at the end if any failed, so that
// tools/test_datasheet_corrections.py can run the same file on the sources of
// the commit before the corrections and see the "corrected" checks fail there
// while the "control" checks pass in both. BEFORE_CORRECTIONS is defined for
// that run only, because the older top has no rsp_unclaimed output.
// Authored register values, no firmware, font or imported media. The clock is
// the text clock (Miscellaneous Output clock select 1), so an undivided dot
// clock is one pixel enable per clk.
module datasheet_corrections_tb;
 reg clk=0;always #5 clk=~clk;reg reset_n=0;
 reg req_valid=0,req_io=1,req_write=0;reg[19:0]req_addr=0;reg[7:0]req_data=0;
 wire req_ready,rsp_valid,rsp_error,rsp_unclaimed,backend_valid,backend_write,video_valid,video_reserved,configured,fault,hsync,vsync;
 wire[7:0]rsp_data;wire[15:0]backend_addr,video_addr;wire[31:0]backend_wdata;wire[3:0]backend_mask;
 wire[11:0]raster_x;wire[10:0]raster_y;wire raster_visible,pixel_ce_out,raster_border;
 wire[4:0]red,blue;wire[5:0]green;
 reg backend_rsp=0,backend_error=0,video_rsp=0,inject_memory_error=0;reg[31:0]backend_rdata=0;reg[127:0]video_data=0;
 reg busy=0,saved_cpu=0,saved_write=0;reg[15:0]saved_addr=0;reg[31:0]saved_data=0;reg[3:0]saved_mask=0;integer delay_cycles=0;
 wire bridge_idle=!busy,backend_ready=!busy && !video_valid && !video_reserved,video_ready=!busy;
 wire dot_ce=1'b0,pclk_divided,crt_irq;wire [1:0] vclk_select;wire monitor_detect=1'b0;wire [79:0] scan_config;wire ds16_n,sfdbk_n;wire video_font;
`ifdef BEFORE_CORRECTIONS
 assign rsp_unclaimed=0;assign pclk_divided=0;assign vclk_select=0;assign crt_irq=0;assign scan_config=0;
 palim_pvga1a_video dut(.clk(clk),.reset_n(reset_n),.bridge_idle(bridge_idle),.req_valid(req_valid),.req_io(req_io),.req_write(req_write),
  .req_addr(req_addr),.req_data(req_data),.req_ready(req_ready),.rsp_valid(rsp_valid),.rsp_error(rsp_error),.rsp_data(rsp_data),
  .backend_valid(backend_valid),.backend_write(backend_write),.backend_ready(backend_ready),.backend_rsp(backend_rsp),.backend_error(backend_error),
  .backend_addr(backend_addr),.backend_wdata(backend_wdata),.backend_mask(backend_mask),.backend_rdata(backend_rdata),
  .video_valid(video_valid),.video_reserved(video_reserved),.video_addr(video_addr),.video_ready(video_ready),.video_rsp(video_rsp),.video_data(video_data),
  .raster_x(raster_x),.raster_y(raster_y),.raster_visible(raster_visible),.configured(configured),.fault(fault),.hsync(hsync),.vsync(vsync),
  .pixel_ce_out(pixel_ce_out),.raster_border(raster_border),.red(red),.blue(blue),.green(green));
`else
 palim_pvga1a_video dut(.*);
`endif
 reg[31:0]ram[0:65535];integer backend_accepts=0;
 always @(posedge clk)begin
  backend_rsp<=0;video_rsp<=0;backend_error<=0;
  if(!reset_n)busy<=0;
  else if(!busy)begin
   if(video_valid && video_ready)begin busy<=1;saved_cpu<=0;saved_addr<=video_addr;delay_cycles<=3;end
   else if(backend_valid && backend_ready)begin
    busy<=1;saved_cpu<=1;saved_addr<=backend_addr;saved_write<=backend_write;saved_data<=backend_wdata;saved_mask<=backend_mask;delay_cycles<=2;
    backend_accepts<=backend_accepts+1;
   end
  end else if(delay_cycles!=0)delay_cycles<=delay_cycles-1;
  else begin
   busy<=0;
   if(saved_cpu)begin
    backend_rsp<=1;backend_error<=inject_memory_error;backend_rdata<=ram[saved_addr];
    if(saved_write)for(integer n=0;n<4;n++)if(saved_mask[n])ram[saved_addr][n*8+:8]<=saved_data[n*8+:8];
   end else begin video_rsp<=1;for(integer n=0;n<4;n++)video_data[n*32+:32]<=ram[16'(saved_addr+n)];end
  end
 end
 integer failures=0,checks=0;
 task check(input string name,input bit ok);
  checks++;
  if(ok)$display("PASS %s",name);else begin $display("FAIL %s",name);failures++;end
  $fflush();
 endtask
 // One host cycle; the response is left in got_*.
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
 task pair(input[19:0]p,input[7:0]i,d);io_write(p,i);io_write(p+1,d);endtask
 task ac(input[7:0]i,d);io_write(20'h3c0,i);io_write(20'h3c0,d);endtask
 function[7:0]crt(input integer i,input bit forty);
  case(i)
   0:crt=forty?8'h2d:8'h5f;1:crt=forty?8'h27:8'h4f;2:crt=forty?8'h28:8'h50;3:crt=forty?8'h90:8'h82;
   4:crt=forty?8'h2b:8'h54;5:crt=forty?8'h8f:8'h80;
   6:crt='hbf;7:crt='h1f;9:crt='h4f;10:crt='h20;11:crt='h0f;16:crt='h9c;17:crt='h0e;18:crt='h8f;
   19:crt=forty?8'h14:8'h28;20:crt='h0e;21:crt='h96;22:crt='hb9;23:crt='ha3;24:crt='hff;
   default:crt=0;
  endcase
 endfunction
 // Text mode at the text clock. seq01 is Sequencer register 1: 00 is nine
 // dots, 01 eight dots, 08 nine dots with the dot clock divided by two.
 task program_text(input[7:0]pr2,seq01,input bit forty);
  cycle(1,0,20'h3da,0);io_write(20'h3c0,0);
  io_write(20'h3c2,8'h67);
  pair(20'h3ce,15,5);pair(20'h3ce,14,0);pair(20'h3ce,12,pr2);pair(20'h3ce,13,0);
  pair(20'h3c4,1,seq01);pair(20'h3c4,2,3);pair(20'h3c4,3,0);pair(20'h3c4,4,2);
  pair(20'h3ce,5,16);pair(20'h3ce,6,14);pair(20'h3ce,8,255);
  pair(20'h3d4,17,14);
  for(integer n=0;n<25;n++)pair(20'h3d4,8'(n),crt(n,forty));
  cycle(1,0,20'h3da,0);
  for(integer n=0;n<16;n++)ac(8'(n),8'(n));
  ac(16,12);ac(18,15);ac(19,seq01[0]?8'd0:8'd8);ac(20,0);io_write(20'h3c0,32);
 endtask
 // Wait for a configured raster, then measure it on the outputs only.
 integer measured_enables=0,measured_line=0;bit measured_configured=0;
 task measure;
  integer timeout,edges,first,last,now;bit old_hsync;
  repeat(8)@(negedge clk);
  timeout=0;
  while(!configured && timeout<600000)begin @(negedge clk);timeout++;end
  measured_configured=configured && !fault;measured_enables=0;measured_line=0;
  if(measured_configured)begin
   // Skip the first lines after the start, then 18,000 clocks: twenty lines
   // of 900 clocks at the standard 720-dot text rate.
   repeat(4000)@(negedge clk);
   edges=0;first=0;last=0;now=0;old_hsync=hsync;
   repeat(18000)begin
    @(negedge clk);now++;
    if(pixel_ce_out)measured_enables++;
    if(old_hsync && !hsync)begin if(edges==0)first=now;last=now;edges++;end
    old_hsync=hsync;
   end
   if(edges>1)measured_line=(last-first)/(edges-1);
   if(!configured || fault)measured_configured=0;
  end
  $display("INFO configured=%0d pixel enables in 18000 clocks=%0d clocks per line=%0d",measured_configured,measured_enables,measured_line);
 endtask
 function bit near(input integer value,want);
  near=value>=want-2 && value<=want+2;
 endfunction
 integer before_accepts;
 initial begin
  for(integer n=0;n<65536;n++)ram[n]=0;
  repeat(3)@(negedge clk);reset_n=1;

  // ---- Video RAM claim, on the top of the controller ----------------------
  // After reset Miscellaneous Output is 00: CPU access to the video RAM is
  // disabled (19-47) and the chip does not decode the memory cycle.
  before_accepts=backend_accepts;
  cycle(0,0,20'ha0000,0);
  check("corrected: read with the video RAM disabled is not claimed and is not an error",got_unclaimed && !got_error);
  cycle(0,1,20'ha0000,8'h5a);
  check("corrected: write with the video RAM disabled is not claimed and is not an error",got_unclaimed && !got_error);
  check("control: a disabled video RAM is never reached",backend_accepts==before_accepts);
  // Enabled, byte-planar, range 01 (A0000-AFFFF).
  io_write(20'h3c2,8'h63);pair(20'h3ce,15,5);
  pair(20'h3c4,2,15);pair(20'h3c4,4,6);pair(20'h3ce,4,0);pair(20'h3ce,5,0);pair(20'h3ce,6,5);pair(20'h3ce,8,255);
  cycle(0,1,20'ha0123,8'ha7);
  check("control: write inside the selected range is served",!got_error && !got_unclaimed);
  cycle(0,0,20'ha0123,0);
  check("control: read inside the selected range returns the stored byte",!got_error && !got_unclaimed && got_data==8'ha7);
  before_accepts=backend_accepts;
  cycle(0,0,20'hb8000,0);
  check("corrected: read outside the selected range is not claimed and is not an error",got_unclaimed && !got_error);
  cycle(0,1,20'hb8000,8'h11);
  check("corrected: write outside the selected range is not claimed and is not an error",got_unclaimed && !got_error);
  check("control: an access outside the selected range does not reach the memory",backend_accepts==before_accepts);
  // Range 11 (B8000-BFFFF): A0000 is now outside.
  pair(20'h3ce,6,8'h0c);
  cycle(0,0,20'ha0123,0);
  check("corrected: A0000 is not claimed when the range is B8000-BFFFF",got_unclaimed && !got_error);
  cycle(0,0,20'hb8123,0);
  check("control: B8000 is served when the range is B8000-BFFFF",!got_error && !got_unclaimed);
  // A claimed cycle that the model cannot serve stays an error.
  pair(20'h3ce,11,8'h10);
  cycle(0,0,20'ha0123,0);
  check("control: a memory map of PR1 bits 5:4 that the model lacks is refused with an error",got_error && !got_unclaimed);
  pair(20'h3ce,11,8'h00);pair(20'h3ce,6,5);
  // PR4 bit 4 tristates the memory pins; the chip still decodes the cycle.
  pair(20'h3ce,14,8'h10);before_accepts=backend_accepts;
  cycle(0,0,20'ha0123,0);
  check("control: a claimed read with PR4 bit 4 set is an error and does not reach the memory",got_error && !got_unclaimed && backend_accepts==before_accepts);
  cycle(0,0,20'hb8000,0);
  check("corrected: PR4 bit 4 does not turn an unclaimed cycle into an error",got_unclaimed && !got_error);
  pair(20'h3ce,14,0);
  // A failure of the backing memory is still reported.
  inject_memory_error=1;cycle(0,0,20'ha0123,0);inject_memory_error=0;
  check("control: an error of the backing memory is reported on a claimed read",got_error && !got_unclaimed);
  cycle(1,0,20'h3bf,0);
  check("control: an undecoded I/O port reads FF without error",!got_error && got_data==8'hff);

  // ---- PR2 bit 0, measured on pixel_ce_out and hsync ----------------------
  // 80 columns of nine dots: one enable per clock, 100 characters = 900 clocks.
  program_text(8'h01,8'h00,0);measure();
  check("control: 80 columns with PR2 bit 0 set have an undivided dot clock and a 900-clock line",
   measured_configured && near(measured_enables,18000) && measured_line==900);
  program_text(8'h00,8'h00,0);measure();
  check("corrected: 80 columns with PR2 bit 0 clear have an undivided dot clock",measured_configured && near(measured_enables,18000));
  check("corrected: 80 columns with PR2 bit 0 clear have a 900-clock line",measured_configured && measured_line==900);
  // 40 columns: Sequencer Clocking Mode bit 3 halves the dot clock, 50 characters.
  program_text(8'h01,8'h08,1);measure();
  check("control: 40 columns with PR2 bit 0 set have the dot clock divided by two and a 900-clock line",
   measured_configured && near(measured_enables,9000) && measured_line==900);
  program_text(8'h00,8'h08,1);measure();
  check("corrected: 40 columns with PR2 bit 0 clear have the dot clock divided by two, not by four",measured_configured && near(measured_enables,9000));
  check("corrected: 40 columns with PR2 bit 0 clear have a 900-clock line",measured_configured && measured_line==900);
  // PR2 bits 4:3 = 01 select seven dots: 100 characters = 700 clocks.
  program_text(8'h09,8'h01,0);measure();
  check("control: seven dots with PR2 bit 0 set are displayed with a 700-clock line",
   measured_configured && near(measured_enables,18000) && measured_line==700);
  program_text(8'h08,8'h01,0);measure();
  check("corrected: seven dots with PR2 bit 0 clear are displayed with a 700-clock line",
   measured_configured && near(measured_enables,18000) && measured_line==700);

  $display("SUMMARY checks=%0d failures=%0d",checks,failures);
  if(failures!=0)$fatal(1,"datasheet correction checks failed: %0d",failures);
  $display("PASS datasheet corrections: %0d checks",checks);$finish;
 end
 initial begin #400000000;$fatal(1,"datasheet corrections watchdog");end
endmodule
