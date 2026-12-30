// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Every value of the two panning registers keeps a picture on the screen:
// AC13 (PVGA1A 19-75/76), with the values that its table does not list, and
// CRT08 bits 6-5 (19-58) in text. The values are written while the picture is
// shown and the next frames are compared dot by dot with a model of the text
// or of the graphics mode; HSYNC and VSYNC have to go on meanwhile.
// tools/test_panning_values.py runs it on the current sources, where every
// check passes, and on the commit before them, where the "corrected" checks
// fail and the "control" checks pass.
module panning_values_tb;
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
 localparam M0D=0,M12=1,M13=2,M5E=3,T9=4,T8=5;
 function integer dots(input integer mode);dots=mode==M0D?320:mode==T9?720:640;endfunction
 function integer lines(input integer mode);lines=mode==M12?480:400;endfunction
 function[7:0]crt(input integer mode,i);
  if(mode>=T9)case(i)
   0:crt=8'h5f;1:crt=8'h4f;2:crt=8'h50;3:crt=8'h82;4:crt=8'h55;5:crt=8'h81;6:crt=8'hbf;7:crt=8'h1f;9:crt=8'h4f;10:crt=8'h20;
   16:crt=8'h9c;17:crt=8'h0e;18:crt=8'h8f;19:crt=8'h28;20:crt=8'h1f;21:crt=8'h96;22:crt=8'hb9;23:crt=8'ha3;24:crt=8'hff;
   default:crt=0;
  endcase else case(i)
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
  bit text,packed_mode;text=mode>=T9;packed_mode=mode==M13 || mode==M5E;
  cycle(1,0,20'h3da,0);cycle(1,1,20'h3c0,0);cycle(1,1,20'h3c2,mode==M12?8'he3:mode==T9?8'h67:8'h63);
  pair(20'h3ce,15,5);pair(20'h3ce,11,text?8'h00:8'h40);pair(20'h3ce,9,0);pair(20'h3ce,10,0);pair(20'h3ce,14,mode==M5E?1:0);pair(20'h3ce,12,0);pair(20'h3ce,13,0);
  pair(20'h3c4,1,mode==M0D?9:mode==T9?0:1);pair(20'h3c4,2,text?3:15);pair(20'h3c4,3,0);pair(20'h3c4,4,packed_mode?8'h0e:text?8'h02:8'h06);
  pair(20'h3ce,0,0);pair(20'h3ce,1,0);pair(20'h3ce,3,0);pair(20'h3ce,4,0);pair(20'h3ce,5,packed_mode?8'h40:text?8'h10:8'h00);pair(20'h3ce,6,text?8'h0e:8'h05);pair(20'h3ce,8,255);
  pair(20'h3d4,17,0);for(integer n=0;n<25;n++)pair(20'h3d4,8'(n),crt(mode,n));
  cycle(1,0,20'h3da,0);for(integer n=0;n<16;n++)ac(8'(n),8'(n));
  ac(16,text?8'h00:packed_mode?8'h41:8'h01);ac(17,0);ac(18,15);ac(19,mode==T9?8:0);ac(20,0);cycle(1,1,20'h3c0,32);
  repeat(70000)@(negedge clk);
  for(integer n=0;!configured && n<2000000;n++)@(negedge clk);
 endtask
 // The palette stays on the screen while these are written.
 task fine(input[7:0]v);cycle(1,0,20'h3da,0);cycle(1,1,20'h3c0,8'h33);cycle(1,1,20'h3c0,v);endtask
 task mode_control(input[7:0]v);cycle(1,0,20'h3da,0);cycle(1,1,20'h3c0,8'h30);cycle(1,1,20'h3c0,v);endtask
 task coarse(input[1:0]v);pair(20'h3d4,8,{1'b0,v,5'b0});endtask
 integer waited;
 task edge_of(input bit vertical);
  bit old;old=1;waited=0;
  while(!((vertical?vsync:hsync) && !old) && waited<4000000)begin old=vertical?vsync:hsync;@(negedge clk);waited++;end
 endtask
 // ---- Text ----------------------------------------------------------------
 reg[7:0]chars[0:4095],attributes[0:4095];
 function[7:0]glyph(input integer c,scan);glyph=pattern(18'(c*32+scan)^18'h15555);endfunction
 task fill_text;
  pair(20'h3c4,2,4);pair(20'h3c4,4,6);pair(20'h3ce,5,0);pair(20'h3ce,6,4);
  for(integer c=0;c<256;c++)for(integer s=0;s<32;s++)cycle(0,1,20'ha0000+20'(c*32+s),glyph(c,s));
  program_mode(T9);
  for(integer n=0;n<4096;n++)begin
   chars[n]=pattern(18'(n)^18'h0a00);attributes[n]=pattern(18'(n)^18'h1b00);
   if(attributes[n][3:0]==attributes[n][7:4])attributes[n][0]=!attributes[n][0];
   cycle(0,1,20'hb8000+20'(n*2),chars[n]);cycle(0,1,20'hb8001+20'(n*2),attributes[n]);
  end
 endtask
 // One dot of the text: x with the shift in it, a line and the first cell.
 function[3:0]text_dot(input integer mode,x,y,first,input bit inverted);
  integer cell_number,dot,width;reg[7:0]g;
  begin
   width=mode==T9?9:8;cell_number=first+(y/16)*80+x/width;dot=x%width;g=glyph(chars[cell_number],y%16);
   text_dot=(inverted || dot<8 && g[7-dot])?attributes[cell_number][3:0]:attributes[cell_number][7:4];
  end
 endfunction
 // ---- Frames --------------------------------------------------------------
 // The next whole frame against the model. From line `split` on, a text starts
 // again at cell 0 with its own shift. Dots inside the cell of the cursor are
 // counted apart: cursor_dots those that are inverted.
 integer bad,split=1000,split_shift=0,split_bytes=0,cursor_cell=-1,cursor_dots;
 task compare(input integer mode,shift,bytes);
  integer col,row,wrong,timeout,x,y,a,width,screen_cell;reg[7:0]index,b;
  if(vsync===1'b1)for(integer n=0;vsync && n<4000000;n++)@(negedge clk);
  edge_of(1);col=0;row=0;wrong=0;cursor_dots=0;timeout=0;width=mode==T9?9:8;
  while(row<lines(mode) && timeout<2000000)begin
   @(negedge clk);timeout++;
   if(pixel_ce_out && raster_visible && !raster_border)begin
    x=col+shift;y=mode==M12 || mode==M5E?row:row/2;
    case(mode)
     M13:index=pattern(18'(y*320+x/2));
     M5E:index=pattern(18'(y*640+x));
     T8,T9:index={4'b0,row<split?text_dot(mode,x,row,bytes,1'b0):text_dot(mode,col+split_shift,row-split,split_bytes,1'b0)};
     default:begin index=0;a=y*(mode==M0D?40:80)+x/8;for(integer p=0;p<4;p++)begin b=pattern(18'(a*4+p));index[p]=b[7-x%8];end end
    endcase
    if({red,green,blue}!==colour(index))begin
     screen_cell=bytes+(row/16)*80+x/width;
     if(mode>=T9 && screen_cell==cursor_cell && {red,green,blue}===colour({4'b0,text_dot(mode,x,row,bytes,1'b1)}))cursor_dots++;
     else begin
      if(wrong==0)$display("first wrong dot: x=%0d y=%0d",col,row);
      wrong++;
     end
    end
    col++;if(col==dots(mode))begin col=0;row++;end
   end
  end
  bad=row==lines(mode)?wrong:lines(mode)*dots(mode);
 endtask
 task frame(input string name,input integer mode,shift,bytes);
  compare(mode,shift,bytes);
  $display("DOTS %s: %0d wrong of %0d, configured %b, fault %b",name,bad,lines(mode)*dots(mode),configured,fault);
  check(name,configured && !fault && bad==0);
 endtask
 // HSYNC pulses from one VSYNC to the next, twice, with a write before them.
 task sync(input string name,input integer total,input bit bytes,input[7:0]v);
  integer pulses[0:1];bit old_h,old_v;integer n;
  edge_of(1);if(bytes)coarse(v[1:0]);else fine(v);
  for(integer f=0;f<2;f++)begin
   pulses[f]=0;old_v=1;old_h=hsync;n=0;
   while(!(vsync && !old_v) && n<4000000)begin old_v=vsync;@(negedge clk);if(hsync && !old_h)pulses[f]++;old_h=hsync;n++;end
  end
  $display("HSYNC %s: %0d and %0d pulses",name,pulses[0],pulses[1]);
  check(name,pulses[0]>=total-1 && pulses[0]<=total && pulses[1]==total);
 endtask
 task value(input string name,input integer mode,input[7:0]v,input integer shift);fine(v);frame(name,mode,shift,0);endtask
 // Byte panning is taken once a frame, before the vertical retrace.
 task bytes_of(input string name,input integer mode,input[1:0]v,input integer shift);coarse(v);edge_of(1);frame(name,mode,shift,32'(v));endtask
 integer seen;
 initial begin
  for(integer n=0;n<65536;n++)for(integer p=0;p<4;p++)ram[n][p*8+:8]=pattern(18'(n*4+p));
  repeat(3)@(negedge clk);reset_n=1;
  cycle(1,1,20'h3c2,8'h63);cycle(1,1,20'h3c6,255);cycle(1,1,20'h3c8,0);
  for(integer n=0;n<256;n++)begin cycle(1,1,20'h3c9,8'(n>>2));cycle(1,1,20'h3c9,8'(n&63));cycle(1,1,20'h3c9,8'(((n&15)<<2)|((n>>2)&3)));end
  // ---- Graphics, AC13 -----------------------------------------------------
  program_mode(M0D);value("control: mode 0D, AC13 = 7: 7 dots",M0D,7,7);
  value("corrected: mode 0D, AC13 = 9: 1 dot",M0D,9,1);
  program_mode(M12);value("control: mode 12, AC13 = 7: 7 dots",M12,7,7);
  sync("corrected: mode 12, AC13 = 8: the sync goes on",525,0,8);
  value("corrected: mode 12, AC13 = 8: no shift",M12,8,0);
  value("corrected: mode 12, AC13 = 15: 7 dots",M12,15,7);
  program_mode(M13);value("control: mode 13, AC13 = 6: 3 pixels",M13,6,6);
  value("corrected: mode 13, AC13 = 3: 1 pixel",M13,3,2);
  value("corrected: mode 13, AC13 = 8: no shift",M13,8,0);
  value("corrected: mode 13, AC13 = 15: 3 pixels",M13,15,6);
  program_mode(M5E);value("control: mode 5E, AC13 = 0",M5E,0,0);
  value("corrected: mode 5E, AC13 = 2: 1 pixel",M5E,2,1);
  value("corrected: mode 5E, AC13 = 6: 3 pixels",M5E,6,3);
  value("corrected: mode 5E, AC13 = 9: no shift",M5E,9,0);
  coarse(3);value("corrected: mode 5E, AC13 = 4 and 3 bytes: 14 pixels",M5E,4,14);
  // ---- Text of nine dots --------------------------------------------------
  fill_text;
  frame("control: text of 9 dots, AC13 = 8: no shift",T9,0,0);
  value("control: text of 9 dots, AC13 = 0: 1 dot",T9,0,1);
  value("control: text of 9 dots, AC13 = 7: 8 dots",T9,7,8);
  sync("corrected: text of 9 dots, AC13 = 9: the sync goes on",449,0,9);
  value("corrected: text of 9 dots, AC13 = 15: no shift",T9,15,0);
  program_mode(T9);
  sync("control: text of 9 dots, 1 byte: the sync goes on",449,1,1);
  bytes_of("corrected: text of 9 dots, 1 byte",T9,1,0);
  bytes_of("corrected: text of 9 dots, 2 bytes",T9,2,0);
  fine(4);bytes_of("corrected: text of 9 dots, 3 bytes and 5 dots",T9,3,5);
  fine(8);bytes_of("corrected: text of 9 dots, back to 0 bytes",T9,0,0);
  // The cursor stays with its character.
  program_mode(T9);cursor_cell=5*80+10;coarse(2);
  pair(20'h3d4,14,8'(cursor_cell>>8));pair(20'h3d4,15,8'(cursor_cell));pair(20'h3d4,11,15);pair(20'h3d4,10,0);edge_of(1);
  seen=0;for(integer n=0;n<20 && seen==0;n++)begin compare(T9,0,2);if(bad!=0 || !configured || fault)seen=-1;else if(cursor_dots!=0)seen=1;end
  $display("CURSOR %0d, %0d dots",seen,cursor_dots);
  check("corrected: text of 9 dots, 2 bytes: the cursor stays on its character",seen==1);cursor_cell=-1;
  // Split screen at line 208: AC10 bit 5 takes AC13 out of the lower part.
  program_mode(T9);split=208;pair(20'h3d4,24,8'd207);pair(20'h3d4,7,8'h0f);pair(20'h3d4,9,8'h0f);
  repeat(70000)@(negedge clk);for(integer n=0;!configured && n<2000000;n++)@(negedge clk);
  fine(2);split_shift=3;split_bytes=0;edge_of(1);frame("control: text of 9 dots, split screen, 3 dots",T9,3,0);
  mode_control(8'h20);split_shift=0;edge_of(1);frame("control: text of 9 dots, split screen, 3 dots only above",T9,3,0);
  split_bytes=2;bytes_of("corrected: text of 9 dots, split screen, 2 bytes, 3 dots only above",T9,2,3);
  split=1000;
  // ---- Text of eight dots -------------------------------------------------
  program_mode(T8);frame("control: text of 8 dots, AC13 = 0",T8,0,0);
  value("control: text of 8 dots, AC13 = 7: 7 dots",T8,7,7);
  value("corrected: text of 8 dots, AC13 = 8: no shift",T8,8,0);
  value("corrected: text of 8 dots, AC13 = 11: 3 dots",T8,11,3);
  program_mode(T8);bytes_of("corrected: text of 8 dots, 1 byte",T8,1,0);
  if(failures)$fatal(1,"panning values: %0d of %0d checks failed",failures,checks);
  $display("PASS panning values: %0d checks",checks);$finish;
 end
 initial begin #4000000000;$display("FAIL control: watchdog");$fatal(1,"watchdog");end
endmodule
