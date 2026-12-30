// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Chain-4 and doubleword addressing over the whole display memory (PVGA1A
// 19-87/88): with PR1 bits 7:6 = 01 the CPU reaches 256 KiB through PR0A and
// PR0B and the display goes on past 64 KiB; with 00, the IBM organization,
// both stay in 64 KiB. The byte pattern does not repeat, so a wrong address
// shows. Frames of mode 5Eh (640x400, one byte per dot, the register values of
// the Paradise video BIOS), 13h, 12h and 720x400 text are checked dot by dot.
// tools/test_chain4_banks.py runs it on the current sources, where every check
// passes, and on the commit before them, where the "corrected" checks fail and
// the "control" checks pass. ADDRESSING builds the top with
// PR1_ADDRESSING_ONLY and PR0_SEVEN_BIT_OFFSET and adds PR1 = 80 and C0.
module chain4_banks_tb;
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
`elsif ADDRESSING
 palim_pvga1a_video #(.PR1_ADDRESSING_ONLY(1),.PR0_SEVEN_BIT_OFFSET(1)) dut(.*);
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
 function[7:0]font(input integer c,scan);font=pattern(18'(c*32+scan)^18'h15555);endfunction
 // ---- Modes ---------------------------------------------------------------
 localparam M5E=0,M13=1,M12=2,TEXT=3;
 function[7:0]crt(input integer mode,i);
  case(i)
   0:crt='h5f;1:crt='h4f;2:crt='h50;3:crt=mode==M5E?8'h02:8'h82;4:crt=mode==TEXT?8'h55:8'h54;5:crt=mode==TEXT?8'h81:8'h80;
   6:crt=mode==M12?8'h0b:8'hbf;7:crt=mode==M12?8'h3e:8'h1f;
   9:crt=mode==M13?8'h41:mode==TEXT?8'h4f:8'h40;10:crt=mode==TEXT?8'h20:8'h00;
   16:crt=mode==M12?8'hea:8'h9c;17:crt=mode==M12?8'h0c:8'h0e;18:crt=mode==M12?8'hdf:8'h8f;
   19:crt=mode==M5E?8'h50:8'h28;20:crt=mode==M12?8'h00:mode==TEXT?8'h1f:8'h40;
   21:crt=mode==M12?8'he7:8'h96;22:crt=mode==M12?8'h04:8'hb9;23:crt=mode==M12?8'he3:8'ha3;24:crt='hff;
   default:crt=0;
  endcase
 endfunction
 // CPU format: chain-4, or one plane at a time.
 task host(input bit chained,input[7:0]pr1);
  pair(20'h3ce,15,5);pair(20'h3ce,11,pr1);pair(20'h3ce,9,0);pair(20'h3ce,10,0);
  pair(20'h3c4,2,15);pair(20'h3c4,4,chained?8'h0e:8'h06);
  pair(20'h3ce,0,0);pair(20'h3ce,1,0);pair(20'h3ce,3,0);pair(20'h3ce,4,0);pair(20'h3ce,5,chained?8'h40:8'h00);pair(20'h3ce,6,5);pair(20'h3ce,8,255);
 endtask
 task program_mode(input integer mode,input[7:0]pr1,input[15:0]start);
  cycle(1,0,20'h3da,0);cycle(1,1,20'h3c0,0);
  cycle(1,1,20'h3c2,mode==M12?8'he3:mode==TEXT?8'h67:8'h63);
  host(mode==M5E || mode==M13,pr1);
  pair(20'h3ce,14,mode==M5E?1:0);pair(20'h3ce,12,mode==TEXT?1:0);pair(20'h3ce,13,0);
  pair(20'h3c4,1,mode==TEXT?0:1);
  if(mode==TEXT)begin pair(20'h3c4,2,3);pair(20'h3c4,3,0);pair(20'h3c4,4,2);pair(20'h3ce,5,16);pair(20'h3ce,6,14);end
  pair(20'h3d4,17,0);
  for(integer n=0;n<25;n++)pair(20'h3d4,8'(n),n==12?start[15:8]:n==13?start[7:0]:crt(mode,n));
  cycle(1,0,20'h3da,0);
  for(integer n=0;n<16;n++)ac(8'(n),8'(n));
  ac(16,mode==TEXT?8'h0c:mode==M12?8'h01:8'h41);ac(17,0);ac(18,15);ac(19,mode==TEXT?8:0);ac(20,0);cycle(1,1,20'h3c0,32);
  repeat(70000)@(negedge clk);
 endtask
 // One whole frame against the pattern; bytes past the reach of PR1 wrap.
 task frame(input string name,input integer mode,input[7:0]pr1,input[15:0]start);
  integer col,row,lines,wrong,timeout,a;reg[7:0]index,b;reg[17:0]reach;longint hash;bit old;
  program_mode(mode,pr1,start);
  timeout=0;while(!configured && timeout<2000000)begin @(negedge clk);timeout++;end
  old=vsync;while(!(vsync && !old) && timeout<4000000)begin old=vsync;@(negedge clk);timeout++;end
  reach=pr1[7:6]==0?18'h0ffff:18'h3ffff;
  col=0;row=0;wrong=0;hash=0;lines=mode==M12?480:400;timeout=0;
  while(row<lines && timeout<2000000)begin
   @(negedge clk);timeout++;
   if(pixel_ce_out && raster_visible && !raster_border)begin
    if(mode==TEXT)hash=(hash*31+longint'({red,green,blue}))&64'hffffffffffff;
    else begin
     if(mode==M12)begin
      index=0;a=row*80+col/8;for(integer p=0;p<4;p++)begin b=planar(a,p);index[p]=b[7-col%8];end
     end else index=pattern(18'((mode==M5E?row*640+col:(row/2)*320+col/2)+start*4) & reach);
     if({red,green,blue}!==colour(index))begin
      if(wrong==0)$display("first wrong dot of %s: x=%0d y=%0d",name,col,row);
      wrong++;
     end
    end
    col++;if(col==(mode==TEXT?720:640))begin col=0;row++;end
   end
  end
  if(mode==TEXT)$display("HASH %s: %h",name,hash);
  else $display("DOTS %s: %0d wrong of %0d",name,wrong,lines*640);
  check(name,configured && !fault && row==lines && wrong==0);
 endtask
 // Chain-4 through a bank: PR0A counts 4 KiB pages.
 task fill(input integer first,last);
  for(integer bank=first;bank<=last;bank++)begin
   pair(20'h3ce,9,8'(bank*16));for(integer n=0;n<65536;n++)cycle(0,1,20'ha0000+20'(n),pattern(18'(bank*65536+n)));
  end
 endtask
 integer wrong[0:3];
 task read_banks(input string name);
  for(integer bank=0;bank<4;bank++)begin
   wrong[bank]=0;pair(20'h3ce,9,8'(bank*16));
   for(integer n=0;n<65536;n++)begin cycle(0,0,20'ha0000+20'(n),0);if(got!=pattern(18'(bank*65536+n)))wrong[bank]++;end
  end
  $display("BANKS %s: %0d %0d %0d %0d bytes wrong",name,wrong[0],wrong[1],wrong[2],wrong[3]);
  check(name,wrong[0]+wrong[1]+wrong[2]+wrong[3]==0);
 endtask
 integer errors;
 initial begin
  for(integer n=0;n<65536;n++)ram[n]=0;
  repeat(3)@(negedge clk);reset_n=1;
  cycle(1,1,20'h3c2,8'h63);cycle(1,1,20'h3c6,255);cycle(1,1,20'h3c8,0);
  for(integer n=0;n<256;n++)begin cycle(1,1,20'h3c9,8'(n>>2));cycle(1,1,20'h3c9,8'(n&63));cycle(1,1,20'h3c9,8'(((n&15)<<2)|((n>>2)&3)));end
  // ---- CPU ----------------------------------------------------------------
  host(1,8'h40);fill(0,3);
  read_banks("corrected: chain-4, PR1 = 40: the four banks of PR0A keep their own bytes");
  errors=0;for(integer n=0;n<65536;n++)for(integer p=0;p<4;p++)if(ram[n][p*8+:8]!=pattern(18'(n*4+p)))errors++;
  check("corrected: chain-4, PR1 = 40: byte A is plane A1-A0 of word A17-A2",errors==0);
  // The offset is added before the format, so a window may cross two banks.
  pair(20'h3ce,9,8'h0c);errors=0;
  for(integer n=0;n<65536;n+=61)begin cycle(0,0,20'ha0000+20'(n),0);if(got!=pattern(18'(n+'hc000)))errors++;end
  check("corrected: chain-4, PR0A = 0C goes from bank 0 to bank 1",errors==0);
  pair(20'h3ce,11,8'h48);pair(20'h3ce,9,8'h10);pair(20'h3ce,10,8'h20);errors=0;
  for(integer n=0;n<65536;n+=61)begin cycle(0,0,20'ha0000+20'(n),0);if(got!=pattern(18'(n+(n<32768?'h20000:'h10000))))errors++;end
  check("corrected: chain-4, PR0B serves A0000-A7FFF and PR0A the rest",errors==0);
  host(1,8'h40);fill(0,0);
  host(1,8'h00);errors=0;
  for(integer bank=0;bank<4;bank++)begin
   pair(20'h3ce,9,8'(bank*16));for(integer n=0;n<65536;n+=61)begin cycle(0,0,20'ha0000+20'(n),0);if(got!=pattern(18'(n)))errors++;end
  end
  check("control: chain-4, PR1 = 00: every bank is the same 64 KiB",errors==0);
`ifdef ADDRESSING
  host(1,8'h80);fill(0,3);
  read_banks("corrected: chain-4, PR1 = 80: the four banks of PR0A keep their own bytes");
  // 1 MiB organization on 256 KiB of memory: MA17 and MA16 have no pin.
  host(1,8'hc0);errors=0;pair(20'h3ce,9,8'h10);
  for(integer n=0;n<65536;n+=61)begin cycle(0,0,20'ha0000+20'(n),0);if(got!=pattern(18'(n)))errors++;end
  check("control: chain-4, PR1 = C0: A17 and A16 select nothing",errors==0);
  pair(20'h3ce,9,8'h40);errors=0;
  for(integer n=0;n<65536;n+=61)begin cycle(0,0,20'ha0000+20'(n),0);if(got!=pattern(18'(n+65536)))errors++;end
  check("corrected: chain-4, PR1 = C0: A19 and A18 are MA1 and MA0",errors==0);
  host(1,8'h40);fill(0,0);
  frame("corrected: mode 5E, PR1 = 80: a frame of 256,000 bytes",M5E,8'h80,0);
`endif
  // ---- Display ------------------------------------------------------------
  frame("control: mode 13, PR1 = 00",M13,8'h00,0);
  frame("control: mode 13, PR1 = 40",M13,8'h40,0);
  frame("control: mode 13, PR1 = 00, start 3000: returns to 0 after 64 KiB",M13,8'h00,16'h3000);
  frame("corrected: mode 13, PR1 = 40, start 3000: goes on after 64 KiB",M13,8'h40,16'h3000);
  frame("corrected: mode 5E, PR1 = 40: a frame of 256,000 bytes",M5E,8'h40,0);
  errors=0;pair(20'h3ce,15,5);
  for(integer n=0;n<1024;n++)begin
   if(n%64==0)pair(20'h3ce,9,8'((n/64)*4));
   cycle(0,0,20'ha0000+20'((n%64)*251),0);if(got!=pattern(18'((n/64)*'h4000+(n%64)*251)))errors++;
  end
  check("corrected: mode 5E: the CPU reads the four banks during the display",errors==0 && !fault);
  frame("corrected: mode 5E, PR1 = 40, start 4002: returns to 0 after 256 KiB",M5E,8'h40,16'h4002);
  frame("control: mode 5E, PR1 = 00: repeats after 64 KiB",M5E,8'h00,0);
  // ---- The other formats --------------------------------------------------
  host(0,8'h40);errors=0;
  for(integer p=0;p<4;p++)begin pair(20'h3c4,2,8'(1<<p));for(integer n=0;n<38400;n++)cycle(0,1,20'ha0000+20'(n),planar(n,p));end
  for(integer n=0;n<38400;n++)for(integer p=0;p<4;p++)if(ram[n][p*8+:8]!=planar(n,p))errors++;
  check("control: one plane at a time, byte A is word A",errors==0);
  frame("control: mode 12, PR1 = 40",M12,8'h40,0);
  host(0,8'h00);pair(20'h3c4,2,4);
  for(integer c=0;c<256;c++)for(integer s=0;s<32;s++)cycle(0,1,20'ha0000+20'(c*32+s),font(c,s));
  program_mode(TEXT,0,0);
  for(integer n=0;n<2000;n++)begin cycle(0,1,20'hb8000+20'(n*2),pattern(18'(n)));cycle(0,1,20'hb8001+20'(n*2),pattern(18'(n+5000)));end
  frame("control: text 720x400",TEXT,8'h00,0);
  if(failures)$fatal(1,"chain-4 banks: %0d of %0d checks failed",failures,checks);
  $display("PASS chain-4 banks: %0d checks",checks);$finish;
 end
 initial begin #2000000000;$display("FAIL control: watchdog");$fatal(1,"watchdog");end
endmodule
