// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Horizontal panning (AC13) and byte panning (CRT08 bits 6-5) written while a
// line of a graphics mode is on the screen. Both take part in the number of
// 32-dot groups that the engine fetches for a line, and that number has to be
// one from the beginning to the end of the line. Every second line starts with
// one value and gets the other at a time that sweeps the whole line. The engine
// must not stop, and the next frame, with still values, is checked dot by dot.
// tools/test_panning_inside_line.py runs it on the current sources, where every
// check passes, and on the commit before them, where the "corrected" checks
// fail and the "control" checks pass.
module panning_inside_line_tb;
 reg clk=0;always #5 clk=~clk;reg reset_n=0;
 reg req_valid=0,req_io=1,req_write=0;reg[19:0]req_addr=0;reg[7:0]req_data=0;
 wire req_ready,rsp_valid,rsp_error,rsp_unclaimed,backend_valid,backend_write,video_valid,video_reserved,configured,fault,hsync,vsync;
 wire[7:0]rsp_data;wire[15:0]backend_addr,video_addr;wire[31:0]backend_wdata;wire[3:0]backend_mask;
 wire[11:0]raster_x;wire[10:0]raster_y;wire raster_visible,pixel_ce_out,raster_border;
 wire[4:0]red,blue;wire[5:0]green;
 reg backend_rsp=0,backend_error=0,video_rsp=0;reg[31:0]backend_rdata=0;reg[127:0]video_data=0;
 reg busy=0,saved_cpu=0,saved_write=0;reg[15:0]saved_addr=0;reg[31:0]saved_data=0;reg[3:0]saved_mask=0;integer delay_cycles=0;
 wire bridge_idle=!busy,backend_ready=!busy && !video_valid && !video_reserved,video_ready=!busy;
 wire dot_ce=1'b0,pclk_divided,crt_irq;wire [1:0] vclk_select;wire monitor_detect=1'b0;wire [79:0] scan_config;wire video_font,ds16_n,sfdbk_n;
`ifdef COMPACT
 palim_pvga1a_video #(.SHARED_RASTER(1),.COMPACT_DISPLAY(1),.COMPACT_HOST(1)) dut(.*);
`else
 palim_pvga1a_video dut(.*);
`endif
 // Display memory as the board gives it: 65,536 words of four planes.
 reg[31:0]ram[0:65535];
 always @(posedge clk)begin
  backend_rsp<=0;video_rsp<=0;
  if(!reset_n)busy<=0;
  else if(!busy)begin
   if(video_valid && video_ready)begin busy<=1;saved_cpu<=0;saved_addr<=video_addr;delay_cycles<=2;end
   else if(backend_valid && backend_ready)begin
    busy<=1;saved_cpu<=1;saved_addr<=backend_addr;saved_write<=backend_write;saved_data<=backend_wdata;saved_mask<=backend_mask;delay_cycles<=1;
   end
  end else if(delay_cycles!=0)delay_cycles<=delay_cycles-1;
  else begin
   busy<=0;
   if(saved_cpu)begin
    backend_rsp<=1;backend_rdata<=ram[saved_addr];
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
 reg[7:0]got=0;
 task cycle(input bit io,w,input[19:0]a,input[7:0]d);
  integer timeout;
  timeout=0;
  @(negedge clk);req_io=io;req_write=w;req_addr=a;req_data=d;req_valid=1;
  while(!req_ready)begin @(negedge clk);if(timeout++==20000)$fatal(1,"host ready timeout addr=%h",a);end
  @(negedge clk);req_valid=0;timeout=0;
  while(!rsp_valid)begin @(negedge clk);if(timeout++==20000)$fatal(1,"host response timeout addr=%h",a);end
  if(rsp_error || rsp_unclaimed)$fatal(1,"host cycle io=%b write=%b addr=%h refused",io,w,a);
  got=rsp_data;
 endtask
 task pair(input[19:0]p,input[7:0]i,d);cycle(1,1,p,i);cycle(1,1,p+1,d);endtask
 task ac(input[7:0]i,d);cycle(1,1,20'h3c0,i);cycle(1,1,20'h3c0,d);endtask
 // The byte stored at a linear address of the 256 KiB. No period up to that size.
 function[7:0]pattern(input[17:0]a);
  reg[31:0]h;
  begin h=({14'b0,a}+32'd1)*32'h9e3779b1;h=(h^(h>>15))*32'h85ebca77;pattern=h[31:24]^h[15:8];end
 endfunction
 function[7:0]planar(input integer a,plane);planar=pattern(18'(a*4+plane)^18'h2a5a5);endfunction
 function[15:0]colour(input[7:0]i);colour={i[7:3],i[5:0],i[3:0],i[3]};endfunction
 // ---- Modes ---------------------------------------------------------------
 localparam M0D=0,M12=1,M13=2,M5E=3;
 function integer dots(input integer mode);dots=mode==M0D?320:640;endfunction
 function integer lines(input integer mode);lines=mode==M12?480:400;endfunction
 function[7:0]crt(input integer mode,i);
  case(i)
   0:crt=mode==M0D?8'h2d:8'h5f;1:crt=mode==M0D?8'h27:8'h4f;2:crt=mode==M0D?8'h28:8'h50;
   3:crt=mode==M5E?8'h02:mode==M0D?8'h90:8'h82;4:crt=mode==M0D?8'h2b:8'h54;5:crt=8'h80;
   6:crt=mode==M12?8'h0b:8'hbf;7:crt=mode==M12?8'h3e:8'h1f;
   9:crt=mode==M13?8'h41:mode==M0D?8'hc0:8'h40;
   16:crt=mode==M12?8'hea:8'h9c;17:crt=mode==M12?8'h0c:8'h0e;18:crt=mode==M12?8'hdf:8'h8f;
   19:crt=mode==M5E?8'h50:mode==M0D?8'h14:8'h28;20:crt=mode==M12 || mode==M0D?8'h00:8'h40;
   21:crt=mode==M12?8'he7:8'h96;22:crt=mode==M12?8'h04:8'hb9;23:crt=mode==M12 || mode==M0D?8'he3:8'ha3;24:crt='hff;
   default:crt=0;
  endcase
 endfunction
 task program_mode(input integer mode);
  cycle(1,0,20'h3da,0);cycle(1,1,20'h3c0,0);cycle(1,1,20'h3c2,mode==M12?8'he3:8'h63);
  pair(20'h3ce,15,5);pair(20'h3ce,11,8'h40);pair(20'h3ce,9,0);pair(20'h3ce,10,0);pair(20'h3ce,14,mode==M5E?1:0);pair(20'h3ce,12,0);pair(20'h3ce,13,0);
  pair(20'h3c4,1,mode==M0D?9:1);pair(20'h3c4,2,15);pair(20'h3c4,4,mode==M13 || mode==M5E?8'h0e:8'h06);
  pair(20'h3ce,0,0);pair(20'h3ce,1,0);pair(20'h3ce,3,0);pair(20'h3ce,4,0);pair(20'h3ce,5,mode==M13 || mode==M5E?8'h40:8'h00);pair(20'h3ce,6,5);pair(20'h3ce,8,255);
  pair(20'h3d4,17,0);for(integer n=0;n<25;n++)pair(20'h3d4,8'(n),crt(mode,n));
  cycle(1,0,20'h3da,0);for(integer n=0;n<16;n++)ac(8'(n),8'(n));
  ac(16,mode==M13 || mode==M5E?8'h41:8'h01);ac(17,0);ac(18,15);ac(19,0);ac(20,0);cycle(1,1,20'h3c0,32);
  repeat(70000)@(negedge clk);
  for(integer n=0;!configured && n<2000000;n++)@(negedge clk);
 endtask
 // The two values under test. The palette stays on the screen meanwhile.
 task fine(input[7:0]v);cycle(1,0,20'h3da,0);cycle(1,1,20'h3c0,8'h33);cycle(1,1,20'h3c0,v);endtask
 task coarse(input[7:0]v);pair(20'h3d4,8,{1'b0,v[1:0],5'b0});endtask
 task pan(input bit bytes,input[7:0]v);if(bytes)coarse(v);else fine(v);endtask
 integer waited;
 task edge_of(input bit vertical);
  bit old;old=1;waited=0;
  while(!((vertical?vsync:hsync) && !old) && waited<4000000)begin old=vertical?vsync:hsync;@(negedge clk);waited++;end
 endtask
 // The next whole frame, moved left by `shift` dots, against the pattern.
 integer bad;
 task compare(input integer mode,shift);
  integer col,row,wrong,timeout,x,y,a;reg[7:0]index,b;
  if(vsync===1'b1)while(vsync)@(negedge clk);
  edge_of(1);col=0;row=0;wrong=0;timeout=0;
  while(row<lines(mode) && timeout<2000000)begin
   @(negedge clk);timeout++;
   if(pixel_ce_out && raster_visible && !raster_border)begin
    x=col+shift;y=mode==M12 || mode==M5E?row:row/2;
    case(mode)
     M13:index=pattern(18'(y*320+x/2));
     M5E:index=pattern(18'(y*640+x));
     default:begin index=0;a=y*(mode==M0D?40:80)+x/8;for(integer p=0;p<4;p++)begin b=pattern(18'(a*4+p));index[p]=b[7-x%8];end end
    endcase
    if({red,green,blue}!==colour(index))begin
     wrong++;
    end
    col++;if(col==dots(mode))begin col=0;row++;end
   end
  end
  bad=row==lines(mode)?wrong:lines(mode)*dots(mode);
 endtask
 task frame(input string name,input integer mode,shift);
  compare(mode,shift);
  $display("DOTS %s: %0d wrong of %0d, configured %b, fault %b",name,bad,lines(mode)*dots(mode),configured,fault);
  check(name,configured && !fault && bad==0);
 endtask
 // Two frames: the even lines start with v0 and get v1 after 0, 4, 8... clocks
 // from the sync of the line before, the second frame 2 clocks later.
 task sweep(input string name,input integer mode,input bit bytes,input[7:0]v0,v1);
  integer stopped;stopped=0;program_mode(mode);
  for(integer f=0;f<2;f++)begin
   edge_of(1);pan(bytes,v0);
   for(integer n=0;n<lines(mode)/2+20;n++)begin
    edge_of(0);repeat((n*4+f*2)%(mode==M0D?1800:900))@(negedge clk);
    pan(bytes,v1);edge_of(0);pan(bytes,v0);
    if((fault || !configured) && stopped==0)begin stopped=1;$display("stopped in %s: frame %0d, line pair %0d",name,f,n);end
   end
  end
  edge_of(1);pan(bytes,0);
  frame(name,mode,0);
 endtask
 // One change in one line of a frame, at 24 places of the line: whatever that
 // line shows, the next frame has to be right.
 task single(input string name,input integer mode,input[7:0]v0,v1);
  integer stopped,moved;stopped=0;moved=0;program_mode(mode);
  for(integer n=0;n<24;n++)begin
   edge_of(1);fine(v0);repeat(100)edge_of(0);repeat(n*37)@(negedge clk);fine(v1);
   edge_of(1);fine(0);compare(mode,0);
   if(fault || !configured)stopped++;else if(bad!=0)moved++;
   if(bad!=0)program_mode(mode);
  end
  $display("PLACES %s: of 24, stopped %0d, wrong picture without a fault %0d",name,stopped,moved);
  check(name,stopped==0 && moved==0);
 endtask
 initial begin
  for(integer n=0;n<65536;n++)for(integer p=0;p<4;p++)ram[n][p*8+:8]=pattern(18'(n*4+p));
  repeat(3)@(negedge clk);reset_n=1;
  cycle(1,1,20'h3c2,8'h63);cycle(1,1,20'h3c6,255);cycle(1,1,20'h3c8,0);
  for(integer n=0;n<256;n++)begin cycle(1,1,20'h3c9,8'(n>>2));cycle(1,1,20'h3c9,8'(n&63));cycle(1,1,20'h3c9,8'(((n&15)<<2)|((n>>2)&3)));end
  program_mode(M0D);frame("control: mode 0D, still",M0D,0);fine(3);frame("control: mode 0D, panning 3",M0D,3);coarse(2);frame("control: mode 0D, panning 3 and two bytes",M0D,19);
  program_mode(M12);frame("control: mode 12, still",M12,0);fine(3);frame("control: mode 12, panning 3",M12,3);coarse(2);frame("control: mode 12, panning 3 and two bytes",M12,19);
  program_mode(M13);frame("control: mode 13, still",M13,0);fine(2);frame("control: mode 13, panning 2",M13,2);
  program_mode(M5E);frame("control: mode 5E, still",M5E,0);
  sweep("corrected: mode 0D, panning 3 to 0 inside the lines",M0D,0,3,0);
  sweep("corrected: mode 0D, panning 0 to 3 inside the lines",M0D,0,0,3);
  sweep("corrected: mode 12, panning 3 to 0 inside the lines",M12,0,3,0);
  sweep("corrected: mode 12, panning 0 to 3 inside the lines",M12,0,0,3);
  sweep("control: mode 12, panning 3 to 5 inside the lines",M12,0,3,5);
  sweep("corrected: mode 13, panning 2 to 0 inside the lines",M13,0,2,0);
  sweep("corrected: mode 13, panning 0 to 2 inside the lines",M13,0,0,2);
  sweep("corrected: mode 12, byte panning 1 to 0 inside the lines",M12,1,1,0);
  sweep("corrected: mode 5E, byte panning 1 to 0 inside the lines",M5E,1,1,0);
  sweep("corrected: mode 5E, byte panning 0 to 1 inside the lines",M5E,1,0,1);
  single("corrected: mode 12, one change of panning from 3 to 0",M12,3,0);
  single("corrected: mode 12, one change of panning from 0 to 3",M12,0,3);
  single("control: mode 12, one change of panning from 3 to 5",M12,3,5);
  if(failures)$fatal(1,"panning inside a line: %0d of %0d checks failed",failures,checks);
  $display("PASS panning inside a line: %0d checks",checks);$finish;
 end
 initial begin #2000000000;$display("FAIL control: watchdog");$fatal(1,"watchdog");end
endmodule
