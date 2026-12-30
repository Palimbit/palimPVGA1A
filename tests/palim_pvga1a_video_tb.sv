// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Authored register/font/cell fixture, never a replacement for original-BIOS
// integration. Scoreboard storage is written ONLY by accepted host operations.
module palim_pvga1a_video_tb #(parameter NATIVE_MEMORY=0);
 reg clk=0;always #(NATIVE_MEMORY?17.777778:5) clk=~clk;reg reset_n=0;
 reg req_valid=0,req_io=1,req_write=0;reg[19:0]req_addr=0;reg[7:0]req_data=0;
 wire [11:0] raster_x;wire [10:0] raster_y;wire raster_visible,pixel_ce_out,raster_border;
 wire req_ready,rsp_valid,rsp_error,rsp_unclaimed,backend_valid,backend_write,video_valid,video_reserved,configured,fault,hsync,vsync;
 wire[7:0]rsp_data;wire[15:0]backend_addr,video_addr;wire[31:0]backend_wdata;wire[3:0]backend_mask;
 wire[4:0]red,blue;wire[5:0]green;
 reg backend_error=0,inject_memory_error=0;
 reg backend_rsp=0,video_rsp=0;reg[31:0]backend_rdata=0;reg[127:0]video_data=0;
 reg busy=0,saved_cpu=0,saved_write=0;reg[15:0]saved_addr=0;reg[31:0]saved_data=0;reg[3:0]saved_mask=0;integer delay_cycles=0;
 wire bridge_idle,backend_ready,video_ready;
 // The video clock a board supplies to a build with EXTERNAL_DOT_ENABLE=1: one
 // enable per dot of the selected clock, at the rates of the internal tick.
 wire dot_ce,pclk_divided,crt_irq;wire [1:0] vclk_select;wire monitor_detect=1'b0;wire [79:0] scan_config;wire ds16_n,sfdbk_n;wire video_font;
 palim_pvga1a_video_tick dot_source(.clk(clk),.reset_n(reset_n),.clock_select(vclk_select),.divided(1'b0),.pixel_ce(dot_ce));
 palim_pvga1a_video dut(.*);
 reg[31:0]ram[0:65535];integer transactions=0,reads=0,writes=0,pixels=0;
 reg cursor_stress=0;integer cursor_cycles=0;
 integer previous_x=0,previous_y=0;
 integer scaler_span=0,scaler_lines=0,scaler_expected=0,scaler_dots=0,scaler_blank_chars=0;
 bit scaler_old_de=0,scaler_armed=0;
 // Check the actual exported DE, not just pixels inside the content area.
 // Ignore an initial partial span when enabling a new raster or the screen.
 always @(negedge clk)begin
  if(!configured || !dut.video_enabled || dut.seq_clocking[5])begin
   scaler_span=0;scaler_old_de=0;scaler_armed=0;
  end else if(pixel_ce_out)begin
   scaler_dots=dut.selected_graphics?8:dut.text_engine.dots;
   scaler_blank_chars=({dut.saved_crtc[5*8+7],dut.saved_crtc[3*8+:5]}-
                        dut.saved_crtc[2*8+:6]) & 63;
   scaler_expected=(int'(dut.saved_crtc[0+:8])+5-scaler_blank_chars)*scaler_dots;
   if(raster_visible)scaler_span++;
   if(scaler_old_de && !raster_visible)begin
    if(scaler_armed && scaler_span!=scaler_expected)
     $fatal(1,"exported scaler DE truncated: got=%0d expected=%0d",scaler_span,scaler_expected);
    scaler_armed=1;scaler_lines++;scaler_span=0;
   end
   scaler_old_de=raster_visible;
  end
 end
 always @(negedge clk)begin
  if(cursor_stress)begin
   if(!configured || fault || dut.state!=4)$fatal(1,"cursor write interrupted configured raster");
   if(cursor_cycles>0 && (dut.text_engine.timing.x!=(previous_x==899?0:previous_x+1) ||
      dut.text_engine.timing.y!=(previous_x==899?(previous_y==448?0:previous_y+1):previous_y)))
    $fatal(1,"cursor write restarted timing counters");
   previous_x=dut.text_engine.timing.x;previous_y=dut.text_engine.timing.y;cursor_cycles++;
  end
 end
 generate if(!NATIVE_MEMORY)begin:mock_memory
 assign bridge_idle=!busy;assign backend_ready=!busy && !video_valid && !video_reserved;assign video_ready=!busy;
 always @(posedge clk)begin
  backend_rsp<=0;video_rsp<=0;backend_error<=0;
  if(!reset_n)busy<=0;
  else if(!busy)begin
   if(video_valid && video_ready)begin busy<=1;saved_cpu<=0;saved_addr<=video_addr;delay_cycles<=3;reads++;end
   else if(backend_valid && backend_ready)begin
    busy<=1;saved_cpu<=1;saved_addr<=backend_addr;saved_write<=backend_write;saved_data<=backend_wdata;saved_mask<=backend_mask;delay_cycles<=2;
   end
  end else if(delay_cycles!=0)delay_cycles<=delay_cycles-1;
  else begin
   busy<=0;
   if(saved_cpu)begin
    backend_rsp<=1;backend_error<=inject_memory_error && !saved_write;backend_rdata<=ram[saved_addr];
    if(saved_write)begin writes++;for(integer n=0;n<4;n++)if(saved_mask[n])ram[saved_addr][n*8+:8]<=saved_data[n*8+:8];end
   end else begin video_rsp<=1;for(integer n=0;n<4;n++)video_data[n*32+:32]<=ram[saved_addr+n];end
  end
 end
 end else begin:native_memory
  palim_pvga1a_video_memory storage(.clk(clk),.reset_n(reset_n),.inject_memory_error(inject_memory_error),.bridge_idle(bridge_idle),
   .backend_valid(backend_valid),.backend_write(backend_write),.backend_addr(backend_addr),.backend_wdata(backend_wdata),.backend_mask(backend_mask),
   .backend_ready(backend_ready),.backend_rsp(backend_rsp),.backend_error(backend_error),.backend_rdata(backend_rdata),
   .video_valid(video_valid),.video_reserved(video_reserved),.video_addr(video_addr),.video_ready(video_ready),.video_rsp(video_rsp),.video_data(video_data));
  always @(posedge clk)if(reset_n)begin
   if(video_valid && video_ready)reads++;
   if(backend_valid && backend_ready && backend_write)writes++;
  end
 end endgenerate
 task bus(input bit io,w,input[19:0]a,input[7:0]d,input bit compare,input[7:0]want);
  integer timeout_count;
  timeout_count=0;
  @(negedge clk);req_io=io;req_write=w;req_addr=a;req_data=d;req_valid=1;
  while(!req_ready)begin
   @(negedge clk);timeout_count++;
   if(timeout_count==20000)$fatal(1,"host ready timeout addr=%h mode=%b state=%0d vvalid=%b vreserved=%b port=%b gather=%b gfault=%b",a,dut.selected_graphics,dut.state,video_valid,video_reserved,dut.port_idle,dut.gather_idle,dut.g_fault);
  end
  @(negedge clk);req_valid=0;
  timeout_count=0;
  while(!rsp_valid)begin @(negedge clk);timeout_count++;
   if(timeout_count==20000)$fatal(1,"host response timeout addr=%h",a);
  end
  transactions++;if(rsp_error || rsp_unclaimed || (compare && rsp_data!=want))$fatal(1,"bus %h data=%h want=%h err=%b unclaimed=%b",a,rsp_data,want,rsp_error,rsp_unclaimed);
  @(negedge clk);
 endtask
 task check_graphics_cpu_reads(input integer mode);
  integer offset;
  // Read through the same host port while scanout owns recurring video slots.
  // A VRAM CPU read must keep its serial reply, never become a video quad.
  for(integer plane=0;plane<(mode==1 || mode==3?4:1);plane++)begin
   pair(20'h3ce,4,8'(plane));
   for(integer n=0;n<16;n++)begin
    offset=(n*997)%(mode==0?64128:mode==1?8000:mode==2?16384:64000);
    bus(0,0,(mode==2?20'hb8000:20'ha0000)+20'(offset),0,1,
     pattern_byte(offset,plane));
   end
  end
  pair(20'h3ce,4,0);
  $display("PASS CPU VRAM readback during graphics mode%0d",mode);$fflush();
 endtask
 task pair(input[19:0]p,input[7:0]i,d);bus(1,1,p,i,0,0);bus(1,1,p+1,d,0,0);endtask
 task ac(input[7:0]i,d);bus(1,1,20'h3c0,i,0,0);bus(1,1,20'h3c0,d,0,0);endtask
 function[7:0]crt(input integer i);
  case(i)
   0:crt='h5f;1:crt='h4f;2:crt='h50;3:crt='h02;4:crt='h54;5:crt='h80;
   6:crt='hbf;7:crt='h1f;9:crt='h4f;10:crt='h20;11:crt='h0f;16:crt='h9c;17:crt='h0e;18:crt='h8f;
   19:crt='h28;20:crt='h0e;21:crt='h90;22:crt='hc1;23:crt='ha3;24:crt='hff;
   default:crt=0;
  endcase
 endfunction

 // Authored full-frame graphics fixtures. All image bytes enter through host IO.
 function [7:0] pattern_byte(input integer address,plane);
  pattern_byte=8'((address*37)^(address>>3)^(plane*83)^8'h5a);
 endfunction
 function [15:0] palette_rgb565(input [7:0] index);
  palette_rgb565={index[7:3],index[5:0],index[3:0],index[3]};
 endfunction
 function [7:0] mode_crt(input integer mode,index);
  reg [7:0] value;
  begin
   value=crt(index);
   case(index)
    0:if(mode==1 || mode==2)value=8'h2d;
    1:if(mode==1 || mode==2)value=8'h27;
    2:value=(mode==1 || mode==2)?8'h28:8'h50;
    3:value=(mode==1 || mode==2)?8'h90:8'h82;
    4:value=(mode==1 || mode==2)?8'h2b:8'h54;
    5:value=(mode==1 || mode==2)?8'h8f:8'h80;
    9:value=mode==0?8'h41:mode==1?8'hc0:mode==2?8'hc1:8'h40;
    19:value=mode==1 || mode==2?8'h14:mode==3?8'h50:8'h28;
    20:value=mode==0?8'h40:8'h00;
    21:value=8'h96;
    22:value=8'hb9;
    23:value=mode==2?8'ha2:mode==0?8'ha3:8'he3;
   endcase
   mode_crt=value;
  end
 endfunction
 task set_palette;
  bus(1,1,20'h3c6,255,0,0);bus(1,1,20'h3c8,0,0,0);
  for(integer n=0;n<256;n++)begin
   bus(1,1,20'h3c9,8'(n>>2),0,0);
   bus(1,1,20'h3c9,8'(n&63),0,0);
   bus(1,1,20'h3c9,8'(((n&15)<<2)|((n>>2)&3)),0,0);
  end
 endtask
 task program_graphics(input integer mode);
  bus(1,0,20'h3da,0,0,0);bus(1,1,20'h3c0,0,0,0);
  bus(1,1,20'h3c2,8'h63,0,0);
  pair(20'h3ce,15,5);pair(20'h3ce,14,mode==3?1:0);
  pair(20'h3c4,1,(mode==1 || mode==2)?9:1);
  pair(20'h3c4,2,15);pair(20'h3c4,4,mode==0?14:mode==2?2:6);
  pair(20'h3ce,0,0);pair(20'h3ce,1,0);pair(20'h3ce,3,0);
  pair(20'h3ce,5,mode==0 || mode==3?64:mode==2?48:0);
  pair(20'h3ce,6,mode==2?15:5);pair(20'h3ce,8,255);
  pair(20'h3d4,17,14);
  for(integer n=0;n<25;n++)pair(20'h3d4,8'(n),mode_crt(mode,n));
  bus(1,0,20'h3da,0,0,0);
  for(integer n=0;n<16;n++)ac(8'(n),8'(n));
  ac(16,mode==0 || mode==3?65:1);ac(18,mode==2?3:15);ac(19,0);ac(20,0);
  bus(1,1,20'h3c0,32,0,0);
  set_palette();
 endtask
 task fill_graphics(input integer mode);
  if(mode==0)begin
   for(integer n=0;n<64128;n++)bus(0,1,20'ha0000+20'(n),pattern_byte(n,0),0,0);
  end else if(mode==2)begin
   pair(20'h3c4,2,3);
   for(integer n=0;n<16384;n++)bus(0,1,20'hb8000+20'(n),pattern_byte(n,0),0,0);
  end else begin
   for(integer plane=0;plane<4;plane++)begin
    pair(20'h3c4,2,8'(1<<plane));
    for(integer n=0;n<(mode==3?64000:8000);n++)bus(0,1,20'ha0000+20'(n),pattern_byte(n,plane),0,0);
   end
  end
 endtask
 integer graphics_samples=0,graphics_frames=0,frame_phase=0,phase_cycles=0;
 integer page_bytes=0,fine_pixels=0,split_line=-1,graphics_clip=0;
 always @(posedge clk)begin
  if(frame_phase==0)phase_cycles<=0;
  else if(phase_cycles==3000000)$fatal(1,"frame phase timeout phase=%0d state=%0d cfg=%b ready=%b timing=%b graphics_ok=%b seq=%h text_plan=%b text_cache=%b text_sched=%b crt=%h",frame_phase,dut.state,configured,dut.engine_ready,dut.graphics_engine.timing_ok,dut.graphics_ok,dut.seq_clocking,dut.text_engine.plan_fault,dut.text_engine.cache_fault,dut.text_engine.schedule_fault,dut.crtc);
  else phase_cycles<=phase_cycles+1;
 end
 task check_frame(input integer mode);
  integer col,row,count,width,address,logical_y;reg [7:0] index,b;
  frame_phase=1;phase_cycles=0;wait(configured);frame_phase=0;
  if(!dut.selected_graphics || fault)$fatal(1,"graphics mode%0d selected=%b state=%0d fault=%b port=%b gather=%b g=%b under=%b serializer=%b gc=%b",mode,dut.selected_graphics,dut.state,fault,dut.port_fault,dut.gather_fault,dut.g_fault,dut.graphics_engine.scanout.underrun,dut.graphics_engine.scanout.serializer_fault,dut.graphics_engine.scanout.gc_fault);
  frame_phase=2;phase_cycles=0;wait(dut.graphics_engine.physical_y==401);frame_phase=3;phase_cycles=0;wait(dut.graphics_engine.timing.y==0);frame_phase=0;
  $display("FRAME start mode%0d raw=%0d,%0d",mode,dut.graphics_engine.timing.x,dut.graphics_engine.timing.y);$fflush();
  col=0;row=0;count=0;width=(mode==1 || mode==2?320:640)-graphics_clip;
  frame_phase=4;phase_cycles=0;
  while(row<400)begin
   @(negedge clk);
   if(fault || !configured)$fatal(1,"mode%0d raster fault row=%0d col=%0d",mode,row,col);
   if(pixel_ce_out && raster_visible && !raster_border)begin
    if(col==0 && row<3)$display("ROW start expected=%0d raw=%0d,%0d",row,dut.graphics_engine.timing.x,dut.graphics_engine.timing.y);
    if(mode==0)begin
     if(split_line>=0 && row>split_line)index=pattern_byte(((row-split_line-1)/2)*320+col/2,0);
     else index=pattern_byte((row/2)*320+col/2+page_bytes+fine_pixels,0);
    end
    else if(mode==3)index=pattern_byte(row*160+col/4,col%4);
    else if(mode==1)begin
     index=0;address=(row/2)*40+col/8;
     for(integer plane=0;plane<4;plane++)begin b=pattern_byte(address,plane);index[plane]=b[7-(col%8)];end
    end else begin
     logical_y=row/2;address=(logical_y%2)*8192+(logical_y/2)*80+col/4;
     b=pattern_byte(address,0);index=(b>>(6-2*(col%4)))&3;
    end
    if({red,green,blue}!==palette_rgb565(index))
     $fatal(1,"mode%0d pixel x=%0d y=%0d got=%h want=%h index=%h rawxy=%0d,%0d",mode,col,row,{red,green,blue},palette_rgb565(index),index,dut.graphics_engine.timing.x,dut.graphics_engine.timing.y);
    count++;col++;
    if(col==width)begin col=0;row++;end
   end
  end
  frame_phase=0;graphics_samples+=count;graphics_frames++;
  $display("PASS graphics frame mode%0d samples=%0d reads=%0d writes=%0d",mode,count,reads,writes);$fflush();
 endtask

 integer text_frames=0,text_samples=0,border_samples=0;
 reg verify_border=0;
 always @(negedge clk)if(verify_border && pixel_ce_out && raster_visible && raster_border)begin
  if({red,green,blue}!==palette_rgb565(8'h21))$fatal(1,"overscan palette mismatch rgb=%h",{red,green,blue});
  border_samples++;
 end
 function [7:0] font_byte(input integer scan,plane);
  font_byte=8'((scan*13)^(plane==3?8'h3c:8'ha5));
 endfunction
 task program_text(input integer profile);
  integer columns,maximum,dots;reg [7:0] value;
  columns=(profile==1 || profile==12)?40:(profile>=6 && profile<=8)?76:80;
  maximum=profile==1?7:profile==2?31:15;
  dots=(profile==0 || profile==3)?9:profile==4?7:profile==5?10:8;
  bus(1,0,20'h3da,0,0,0);bus(1,1,20'h3c0,0,0,0);
  bus(1,1,20'h3c2,(profile==0 || profile==3)?8'h67:8'h63,0,0);
  pair(20'h3ce,15,5);pair(20'h3ce,14,0);
  pair(20'h3ce,12,profile==2?33:profile==4?9:profile==5?25:(profile==11 || profile==12)?0:1);
  pair(20'h3ce,13,profile==3?4:0);
  pair(20'h3c4,1,(profile==1 || profile==12)?9:(profile==0 || profile==3)?0:1);
  pair(20'h3c4,3,0);pair(20'h3c4,4,6);
  pair(20'h3ce,5,0);pair(20'h3ce,6,5);pair(20'h3ce,8,255);
  for(integer plane=2;plane<=3;plane++)begin
   pair(20'h3c4,2,8'(1<<plane));
   for(integer n=0;n<32;n++)bus(0,1,20'ha0820+20'(n),font_byte(n,plane),0,0);
  end
  pair(20'h3c4,2,3);pair(20'h3c4,4,2);pair(20'h3ce,5,16);pair(20'h3ce,6,14);
  for(integer n=0;n<columns*50;n++)begin
   bus(0,1,20'hb8000+20'(n*2),"A",0,0);
   bus(0,1,20'hb8001+20'(n*2),8'(15-(n%columns)%2),0,0);
  end
  pair(20'h3d4,17,14);
  for(integer n=0;n<25;n++)begin
   value=crt(n);
   if(n==0 && (profile==1 || profile==12))value=8'h2d;
   if(n==1 && (profile==1 || profile==12))value=8'h27;
   if(n==2 && (profile==1 || profile==12))value=8'h28;
   if(n==3 && (profile==1 || profile==12))value=8'h90;
   if(n==4 && (profile==1 || profile==12))value=8'h2b;
   if(n==5 && (profile==1 || profile==12))value=8'h8f;
   if(n==9)value=8'h40|8'(maximum);
   if(n==1 && profile>=6 && profile<=8)value=75;
   if(n==3 && profile>=6 && profile<=8)value=8'h82 | 8'((profile-5)<<5);
   if(n==5 && profile>=6 && profile<=8)value=8'h80 | 8'((profile-5)<<5);
   if(profile==9 || profile==10)case(n)
    6:value=223;7:value=0;8:value=profile==10?3:0;
    9:value=profile==10?8'h8f:8'h0f;
    16:value=206;17:value=15;18:value=199;21:value=212;22:value=223;23:value=8'ha7;24:value=60;
   endcase
   if(n==10)value=profile==3?1:(profile>=6 && profile<=8)?2:32;
   if(n==11)value=profile==3?1:(profile>=6 && profile<=8)?(8'((profile-5)<<5)|2):15;
   if(n==15)value=profile==3?3:(profile>=6 && profile<=8)?8-(profile):0;
   if(n==19)value=(profile==1 || profile==12)?20:40;
   if(n==21 && profile!=9 && profile!=10)value=8'h96;
   if(n==22 && profile!=9 && profile!=10)value=8'hb9;
   pair(20'h3d4,8'(n),value);
  end
  bus(1,0,20'h3da,0,0,0);
  for(integer n=0;n<16;n++)ac(8'(n),8'(n));
  ac(16,8);ac(17,33);ac(18,15);ac(19,(profile==0 || profile==3)?8:profile==4?3:0);ac(20,0);
  bus(1,1,20'h3c0,32,0,0);
  set_palette();bus(1,1,20'h3c8,15,0,0);
  repeat(3)bus(1,1,20'h3c9,63,0,0);
 endtask
 task check_text_frame(input integer profile);
  integer dots,columns,glyph_height,row,col,source_x,source_col,dot,scan,ink,border_before;
  reg [7:0] glyph,fg;reg [15:0] want;
  columns=(profile==1 || profile==12)?40:(profile>=6 && profile<=8)?76:80;dots=(profile==0 || profile==3)?9:profile==4?7:profile==5?10:8;
  glyph_height=profile==1?8:profile==2?32:profile==3?31:16;
  frame_phase=5;phase_cycles=0;wait(configured);frame_phase=0;
  if(dut.selected_graphics || fault)$fatal(1,"text profile%0d failed configuration",profile);
  frame_phase=6;phase_cycles=0;wait(dut.text_engine.physical_y==401);wait(dut.text_engine.timing.y==0);frame_phase=0;
  col=0;row=0;border_before=border_samples;verify_border=1;frame_phase=7;phase_cycles=0;
  while(row<400)begin
   @(negedge clk);
   if(profile>=6 && profile<=8)begin
    if(dut.text_engine.hs!==!(dut.text_engine.x>=672+(profile-5)*8 && dut.text_engine.x<768+(profile-5)*8))
     $fatal(1,"retrace delay not integrated for text%0d",profile);
    if(dut.text_engine.display_visible!==(dut.text_engine.x>=(profile-5)*8 && dut.text_engine.x<(profile-5)*8+608 && dut.text_engine.physical_y<400))
     $fatal(1,"display skew not integrated for text%0d",profile);
   end
   if(fault || !configured)$fatal(1,"text%0d raster fault x=%0d y=%0d",profile,col,row);
   if(pixel_ce_out && raster_visible && !raster_border)begin
    source_x=col+(profile==4?3:0);source_col=source_x/dots;dot=source_x%dots;scan=row%glyph_height;
    if(profile==9 || profile==10)begin
     if(row<122)scan=((profile==10?3:0)+(profile==10?row/2:row))%16;
     else scan=(profile==10?(row-122)/2:row-122)%16;
    end
    glyph=font_byte(scan,profile==2?3:2);fg=8'(15-source_col%2);
    ink=dot<8?glyph[7-dot]:0;
    if((profile==3 || profile>=6 && profile<=8) && row==2 && source_col==3)ink=1;
    want=ink?(fg==15?16'hffff:palette_rgb565(fg)):16'd0;
    if({red,green,blue}!==want)$fatal(1,"text%0d pixel x=%0d y=%0d dot=%0d scan=%0d rgb=%h want=%h",profile,col,row,dot,scan,{red,green,blue},want);
    col++;text_samples++;
    if(col==columns*dots)begin col=0;row++;end
   end
  end
  frame_phase=0;verify_border=0;text_frames++;
  if(profile>=6 && profile<=8 && border_samples==border_before)$fatal(1,"skew profile lacks visible border");
  $display("PASS text frame profile%0d columns=%0d dots=%0d glyph_height=%0d",profile,columns,dots,glyph_height);$fflush();
 endtask
 task check_memory_error;
  inject_memory_error=1;
  @(negedge clk);req_io=0;req_write=0;req_addr=20'hb8000;req_valid=1;
  while(!req_ready)@(negedge clk);
  @(negedge clk);req_valid=0;
  while(!rsp_valid)@(negedge clk);
  if(!rsp_error)$fatal(1,"VRAM backend error was hidden by IO open-bus policy");
  @(negedge clk);inject_memory_error=0;
  $display("PASS VRAM error propagation; unsupported IO remains open-bus");$fflush();
 endtask
 initial begin
  for(integer n=0;n<65536;n++)ram[n]=0;
  repeat(3)@(negedge clk);reset_n=1;
  bus(1,0,20'h3c2,0,1,8'h10);
  bus(1,1,20'h3c8,0,0,0);bus(1,1,20'h3c9,16,0,0);bus(1,1,20'h3c9,0,0,0);bus(1,1,20'h3c9,0,0,0);bus(1,0,20'h3c2,0,1,0);
  bus(1,1,20'h3c2,8'h67,0,0);bus(1,0,20'h3b5,0,1,255);bus(1,1,20'h3b4,0,0,0);
  bus(1,1,20'h3da,3,0,0);bus(1,0,20'h3ca,0,1,3);
  // BIOS legacy-port writes must neither fault nor mutate real VGA registers.
  bus(1,1,20'h3de,0,0,0);bus(1,0,20'h3de,0,1,255);
  bus(1,1,20'h3df,1,0,0);bus(1,0,20'h3df,0,1,255);
  bus(1,1,20'h3d8,32,0,0);bus(1,0,20'h3d8,0,1,255);
  bus(1,1,20'h3d9,17,0,0);bus(1,0,20'h3d9,0,1,255);
  bus(1,1,20'h3b8,32,0,0);bus(1,0,20'h3b8,0,1,255);
  bus(1,1,20'h3b9,17,0,0);bus(1,0,20'h3b9,0,1,255);
  bus(1,0,20'h3cc,0,1,8'h67);bus(1,0,20'h3ca,0,1,3);
  pair(20'h3ce,15,5);pair(20'h3ce,12,1);
  pair(20'h3c4,1,0);pair(20'h3c4,2,4);pair(20'h3c4,4,6);
  pair(20'h3ce,5,0);pair(20'h3ce,6,5);pair(20'h3ce,8,255);
  for(integer n=0;n<16;n++)bus(0,1,20'ha0820+n,8'hff,0,0);
  if(!NATIVE_MEMORY && ram['h0820][23:16]!=255)$fatal(1,"host font plane2 mapping");
  pair(20'h3c4,2,3);pair(20'h3c4,4,2);pair(20'h3ce,5,16);pair(20'h3ce,6,14);
  bus(0,1,20'hb8000,"A",0,0);bus(0,1,20'hb8001,15,0,0);
  bus(0,0,20'hb8000,0,1,"A");bus(0,0,20'hb8001,0,1,15);
  for(integer n=0;n<25;n++)pair(20'h3d4,8'(n),crt(n));
  bus(1,0,20'h3da,0,0,0);
  for(integer n=0;n<16;n++)ac(8'(n),8'(n));
  ac(16,12);ac(18,15);ac(19,8);ac(20,0);bus(1,1,20'h3c0,32,0,0);
  bus(1,1,20'h3c6,255,0,0);bus(1,1,20'h3c8,0,0,0);
  for(integer n=0;n<16;n++)begin bus(1,1,20'h3c9,n==15?63:0,0,0);bus(1,1,20'h3c9,n==15?63:0,0,0);bus(1,1,20'h3c9,n==15?63:0,0,0);end
  frame_phase=1;phase_cycles=0;wait(configured);frame_phase=0;if(fault)$fatal(1,"renderer prime fault");
  wait(dut.text_engine.timing.y==1 && dut.text_engine.timing.x==0);
  repeat(5)@(negedge clk);
  for(integer x=0;x<900;x++)begin
   if(x<4 && {red,green,blue}!=16'hffff)$fatal(1,"font/cell/DAC pixel x=%d rgb=%h",x,{red,green,blue});
   if(x>=12 && x<720 && {red,green,blue}!=0)$fatal(1,"empty cell pixel x=%d",x);
   pixels++;@(negedge clk);
  end
  if(fault || reads<100 || writes!=18)$fatal(1,"cache/fetch ownership");
  // A live host change must drain/reprime and alter the actual rendered glyph.
  bus(0,1,20'hb8001,0,0,0);
  wait(dut.text_engine.timing.y==400);
  wait(dut.text_engine.timing.y==1 && dut.text_engine.timing.x==0);
  repeat(6)@(negedge clk);if({red,green,blue}!=0)$fatal(1,"row fetch uses current attribute");
  // BIOS-style cursor writes during active scan must preserve the raster.
  cursor_stress=1;
  for(integer n=0;n<32;n++)begin
   pair(20'h3d4,14,0);pair(20'h3d4,15,8'(n));
   pair(20'h3d4,10,n[0]?8'h20:0);pair(20'h3d4,11,15);
   if({dut.text_engine.crtc_config[119:112],dut.text_engine.crtc_config[127:120]}!=16'(n) ||
      dut.text_engine.crtc_config[87:80]!=(n[0]?8'h20:0))$fatal(1,"cursor control not live in serializer");
  end
  repeat(70000)@(negedge clk);cursor_stress=0;
  for(integer mode=0;mode<4;mode++)begin
   graphics_clip=0;program_graphics(mode);$display("FILL start mode%0d",mode);$fflush();fill_graphics(mode);$display("FILL complete mode%0d",mode);$fflush();check_frame(mode);check_graphics_cpu_reads(mode);
   bus(1,0,20'h3da,0,0,0);ac(17,33);bus(1,1,20'h3c0,32,0,0);
   pair(20'h3d4,3,mode_crt(mode,3)|8'((mode==0?1:mode==1?2:3)<<5));
   pair(20'h3d4,5,mode_crt(mode,5)|8'((mode==0?1:mode==1?2:3)<<5));
   graphics_clip=(mode==0?1:mode==1?2:3)*8;
   verify_border=1;check_frame(mode);verify_border=0;
   if(mode==2)begin
    pair(20'h3d4,6,223);pair(20'h3d4,7,16);pair(20'h3d4,16,206);pair(20'h3d4,17,15);
    pair(20'h3d4,18,199);pair(20'h3d4,21,212);pair(20'h3d4,22,223);pair(20'h3d4,23,8'ha6);
    verify_border=1;check_frame(mode);verify_border=0;
    $display("PASS graphics vertical-clock/row-repeat separation");$fflush();
   end
   if(mode==0)begin
    pair(20'h3c4,4,6);if(dut.state!=4)$fatal(1,"CPU chain4 mode change restarted display");
    pair(20'h3c4,4,14);if(dut.state!=4)$fatal(1,"CPU chain4 restore restarted display");
    pair(20'h3c4,1,33);repeat(4)@(negedge clk);
    if(dut.state!=4 || raster_visible || {red,green,blue}!=0)$fatal(1,"screen-off did not blank without resetting raster");
    pair(20'h3c4,1,1);if(dut.state!=4)$fatal(1,"unblank restarted display");
    pair(20'h3d4,12,0);pair(20'h3d4,13,1);page_bytes=4;
    if(dut.state!=4)$fatal(1,"page address restarted video");
    bus(1,0,20'h3da,0,0,0);ac(19,2);bus(1,1,20'h3c0,32,0,0);fine_pixels=1;
    if(dut.state!=4)$fatal(1,"PEL panning restarted video");
    check_frame(0);
    pair(20'h3d4,8,32);page_bytes=8;check_frame(0);
    pair(20'h3d4,8,0);page_bytes=4;
    pair(20'h3d4,7,15);pair(20'h3d4,9,1);pair(20'h3d4,24,127);
    bus(1,0,20'h3da,0,0,0);ac(16,97);bus(1,1,20'h3c0,32,0,0);split_line=127;
    check_frame(0);
    bus(1,0,20'h3da,0,0,0);bus(1,1,20'h3c0,51,0,0);bus(1,0,20'h3c1,0,1,2);
    page_bytes=0;fine_pixels=0;split_line=-1;
   end
  end
  for(integer profile=0;profile<13;profile++)begin program_text(profile);check_text_frame(profile);end
  bus(1,0,20'h3bf,0,1,255);check_memory_error();
  reset_n=0;repeat(3)@(negedge clk);if(configured || video_valid || backend_valid)$fatal(1,"cold reset cancels ports");
  $display("PASS MiSTer shared text/graphics host/scanout: transactions=%0d writes=%0d fetches=%0d pixels=%0d cursor_cycles=%0d borders=%0d; mode03 stride40, host font/cell/DAC, inactive CRTC, feature, sense, live attribute, live cursor without raster restart, reset",transactions,writes,reads,pixels,cursor_cycles,border_samples);$finish;
 end
 initial begin #(NATIVE_MEMORY?10000000000:1000000000);$fatal(1,"PVGA watchdog state=%d ready=%b cfg=%b fault=%b text=%b crtc=%h",dut.state,dut.engine_ready,configured,fault,dut.text_ok,dut.crtc);end
endmodule
