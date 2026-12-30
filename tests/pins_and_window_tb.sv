// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Pins and memory window of the complete controller against the data sheet
// (printed pages): DS16N and SFDBKN (19-9, 19-89), the 128 KiB window of
// Graphics Miscellaneous bits 3:2 = 00 (19-70, 19-87), the interrupt at the
// end of the vertical display with an engine running (19-9) and Feature
// Control bit 3 (19-49). tools/test_pins_and_window.py runs it on the current
// sources, where every check passes, and with BEFORE_PINS on the commit before
// them, where the "corrected" checks fail and the "control" checks pass.
// FREE_SYNC builds the monitor top with FREE_RUNNING_SYNC, whose syncs come
// from the register count while no engine runs. Authored register values; the
// text mode is 720x400 at one dot per clk: lines of 900 clk, 449 lines, 400
// shown, vertical retrace on lines 412 and 413.
module pins_and_window_tb;
 reg clk=0;always #5 clk=~clk;reg reset_n=0;
 reg req_valid=0,req_io=1,req_write=0;reg[19:0]req_addr=0;reg[7:0]req_data=0;
 wire req_ready,rsp_valid,rsp_error,rsp_unclaimed,backend_valid,backend_write,video_valid,video_reserved,configured,fault,hsync,vsync;
 wire[7:0]rsp_data;wire[15:0]backend_addr,video_addr;wire[31:0]backend_wdata;wire[3:0]backend_mask;
 wire[11:0]raster_x;wire[10:0]raster_y;wire raster_visible,pixel_ce_out,raster_border;
 wire[4:0]red,blue;wire[5:0]green;
 reg backend_rsp=0,backend_error=0,video_rsp=0,inject_memory_error=0;reg[31:0]backend_rdata=0;reg[127:0]video_data=0;
 reg busy=0,saved_cpu=0,saved_write=0;reg[15:0]saved_addr=0;reg[31:0]saved_data=0;reg[3:0]saved_mask=0;integer delay_cycles=0;
 wire bridge_idle=!busy,backend_ready=!busy && !video_valid && !video_reserved,video_ready=!busy;
 wire dot_ce=1'b0,pclk_divided,crt_irq;wire [1:0] vclk_select;wire monitor_detect=1'b0;wire [79:0] scan_config;wire video_font,ds16_n,sfdbk_n;
`ifdef BEFORE_PINS
 assign ds16_n=1'bx;assign sfdbk_n=1'bx;
 palim_pvga1a_video dut(.*);
`elsif FREE_SYNC
 palim_pvga1a_video #(.STATUS_FROM_REGISTERS(1),.FREE_RUNNING_SYNC(1)) dut(.*);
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
 task program_text(input[7:0]misc,pr2,seq01,input bit forty);
  cycle(1,0,20'h3da,0);io_write(20'h3c0,0);
  io_write(20'h3c2,misc);
  pair(20'h3ce,15,5);pair(20'h3ce,14,0);pair(20'h3ce,12,pr2);pair(20'h3ce,13,0);
  pair(20'h3c4,1,seq01);pair(20'h3c4,2,3);pair(20'h3c4,3,0);pair(20'h3c4,4,2);
  pair(20'h3ce,5,16);pair(20'h3ce,6,14);pair(20'h3ce,8,255);
  pair(20'h3d4,17,14);
  for(integer n=0;n<25;n++)pair(20'h3d4,8'(n),crt(n,forty));
  cycle(1,0,20'h3da,0);
  for(integer n=0;n<16;n++)ac(8'(n),8'(n));
  ac(16,12);ac(18,15);ac(19,seq01[0]?8'd0:8'd8);ac(20,0);io_write(20'h3c0,32);
 endtask
 localparam longint LINE=900,FRAME=449*LINE;
 longint now=0,irq_at=-1,sync_at=-1;bit old_irq=0,old_sync=0;
 always @(posedge clk)begin
  now++;
  if(crt_irq && !old_irq)irq_at=now;
  if(vsync && !old_sync && irq_at>=0 && sync_at<0)sync_at=now;
  old_irq=crt_irq;old_sync=vsync;
 end
 integer waits=0;
 task wait_engine;
  integer timeout;timeout=0;
  while(!configured && timeout<1200000)begin @(negedge clk);timeout++;end
  waits++;check({"control: the text mode runs ",waits==1?"for the interrupt":waits==2?"after the interrupt":"with negative syncs"},configured && !fault);
  repeat(LINE*4)@(negedge clk);
 endtask
 // Clocks of one frame with VSYNC at the level.
 longint high;
 task count_vsync(input bit level);high=0;repeat(FRAME)begin @(negedge clk);if(vsync==level)high++;end endtask
 function bit near(input longint value,want);near=value>=want-4 && value<=want+4;endfunction
 initial begin
  for(integer n=0;n<65536;n++)ram[n]=0;
  repeat(3)@(negedge clk);reset_n=1;
  io_write(20'h3c2,8'h43);pair(20'h3ce,15,5);
  // ---- DS16N and SFDBKN: PR1 bits 2 and 1 inverted ------------------------
  pair(20'h3ce,11,8'h00);check("corrected: PR1 = 00: DS16N and SFDBKN inactive",ds16_n===1 && sfdbk_n===1);
  pair(20'h3ce,11,8'h04);check("corrected: PR1 bit 2 drives DS16N low",ds16_n===0 && sfdbk_n===1);
  pair(20'h3ce,11,8'h02);check("corrected: PR1 bit 1 drives SFDBKN low",ds16_n===1 && sfdbk_n===0);
  pair(20'h3ce,11,8'h00);
  // ---- 128 KiB window -----------------------------------------------------
  pair(20'h3c4,2,15);pair(20'h3c4,4,6);pair(20'h3ce,4,0);pair(20'h3ce,5,0);pair(20'h3ce,6,1);pair(20'h3ce,8,255);
  cycle(0,1,20'ha0123,8'ha7);cycle(0,0,20'ha0123,0);
  check("control: byte format, A0123 returns the stored byte",!got_error && got_data==8'ha7 && ram['h0123]==32'ha7a7a7a7);
  cycle(0,0,20'hb0123,0);
  check("corrected: byte format, 256 KiB: B0123 is the byte of A0123, MA15-0 = A15-0",!got_error && !got_unclaimed && got_data==8'ha7);
  cycle(0,1,20'hbffff,8'h3c);
  check("corrected: byte format, BFFFF is stored at FFFF",!got_error && ram['hffff]==32'h3c3c3c3c);
  // Odd/even: address bit 0 selects the plane and MA0 is address bit 16.
  pair(20'h3c4,4,2);pair(20'h3ce,5,16);pair(20'h3ce,6,3);
  cycle(0,1,20'ha0200,8'h11);cycle(0,1,20'ha0201,8'h22);
  check("control: odd/even format, A0200 and A0201 are planes 0/2 and 1/3 of word 0200",!got_error && ram['h0200]==32'h22112211);
  cycle(0,1,20'hb0200,8'h33);cycle(0,1,20'hb0201,8'h44);
  check("corrected: odd/even format, B0200 and B0201 are word 0201, MA0 = A16",!got_error && ram['h0201]==32'h44334433 && ram['h0200]==32'h22112211);
  // The page offset of PR0A.
  pair(20'h3c4,4,6);pair(20'h3ce,5,0);pair(20'h3ce,6,1);pair(20'h3ce,9,8'h01);
  cycle(0,1,20'hb8010,8'h5e);
  check("corrected: PR0A = 01 adds 4 KiB in the upper half",!got_error && ram['h9010]==32'h5e5e5e5e);
  pair(20'h3ce,9,0);pair(20'h3ce,6,5);cycle(0,0,20'hb0123,0);
  check("control: B0123 is outside the 64 KiB window",got_unclaimed && !got_error);
`ifdef FREE_SYNC
  // ---- No engine: the syncs of the register count -------------------------
  // No engine accepts PR2 bits 7:6 other than 00.
  io_write(20'h3c2,8'h67);pair(20'h3c4,1,0);pair(20'h3ce,12,8'h40);
  for(integer n=0;n<25;n++)pair(20'h3d4,8'(n),crt(n,0));
  repeat(FRAME)@(negedge clk);
  check("control: no engine takes the layout",!configured);
  count_vsync(1);check("control: count, Feature Control bit 3 = 0: VSYNC is the retrace",near(high,2*LINE));
  io_write(20'h3da,8);repeat(8)@(negedge clk);
  count_vsync(1);check("corrected: count, Feature Control bit 3 = 1: VSYNC is retrace or display",near(high,402*LINE));
  io_write(20'h3da,0);
`endif
  // ---- Interrupt with an engine running -----------------------------------
  program_text(8'h67,1,0,0);wait_engine();
  pair(20'h3d4,17,8'h0e);@(negedge clk);irq_at=-1;sync_at=-1;pair(20'h3d4,17,8'h1e);
  // The write also sets the engine up again, up to one frame later.
  repeat(2*FRAME+200*LINE)@(negedge clk);
  check("corrected: the interrupt comes 12 lines before the retrace, at the end of the display",crt_irq && near(sync_at-irq_at,12*LINE));
  pair(20'h3d4,17,8'h0e);
  // ---- Feature Control bit 3 ----------------------------------------------
  wait_engine();
  count_vsync(1);check("control: Feature Control bit 3 = 0: VSYNC is the retrace, positive",near(high,2*LINE));
  io_write(20'h3da,8);repeat(8)@(negedge clk);
  count_vsync(1);check("corrected: Feature Control bit 3 = 1: VSYNC is retrace or display, positive",near(high,402*LINE));
  io_write(20'h3da,3);repeat(8)@(negedge clk);
  count_vsync(1);check("control: Feature Control bits 1 and 0 leave VSYNC alone",near(high,2*LINE));
  program_text(8'he7,1,0,0);repeat(70000)@(negedge clk);wait_engine();
  io_write(20'h3da,0);repeat(8)@(negedge clk);
  count_vsync(0);check("control: Feature Control bit 3 = 0: VSYNC is the retrace, negative",near(high,2*LINE));
  io_write(20'h3da,8);repeat(8)@(negedge clk);
  count_vsync(0);check("corrected: Feature Control bit 3 = 1: VSYNC is retrace or display, negative",near(high,402*LINE));
  if(failures)$fatal(1,"pins and window: %0d of %0d checks failed",failures,checks);
  $display("PASS pins and window: %0d checks",checks);$finish;
 end
 initial begin #400000000;$display("FAIL control: watchdog");$fatal(1,"watchdog");end
endmodule
