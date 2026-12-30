// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Two display paths side by side, COMPACT_DISPLAY=0 and 1: the shared raster,
// the text engine, the graphics engine and the fetch transport, as
// palim_pvga1a_video connects them. Both receive the same random CRTC
// settings, pixel enables, video memory answers (late ones too, so that the
// graphics queue runs dry) and changes of the live controls; every output is
// compared on every clock.
module compact_display_side #(parameter COMPACT=0) (
 input wire clk,reset_n,engine_reset_n,pixel_ce,run,load_config,selected_graphics,sparse,full_rate,
 input wire [199:0] crtc,input wire [7:0] misc,pr1,pr2,pr3,input wire [5:0] clock_mode,input wire [6:0] graphics_mode,
 input wire [15:0] font_a,font_b,input wire [3:0] hpan,input wire blink,line_graphics,pan_compat,
 input wire video_ready,video_rsp,input wire [127:0] video_data,
 output wire video_valid,video_reserved,output wire [15:0] video_addr,
 output wire engine_ready,source_reserved,port_idle,gather_idle,
 output wire [255:0] outputs
);
 wire [72:0] raster;wire [3:0] text_dots;wire text_active,graphics_active;
 wire t_ready,t_config,t_fault,t_valid,t_reserved,g_ready,g_config,g_fault,g_valid,g_reserved;
 wire [15:0] t_addr,g_addr;wire [127:0] data;wire [3:0] t_color,g_color;wire [7:0] g_packed;wire g_half;
 wire t_visible,t_hs,t_vs,t_window,t_border,g_visible,g_hs,g_vs,g_window,g_border;
 wire [11:0] t_x,g_x;wire [10:0] t_y,g_y;
 wire ready,rsp,stored,port_fault,gather_fault;
 wire source_valid=selected_graphics?g_valid:t_valid;
 assign source_reserved=selected_graphics?g_reserved:t_reserved;
 wire [15:0] source_addr=selected_graphics?g_addr:t_addr;
 assign engine_ready=selected_graphics?g_ready:t_ready;
 generate if(COMPACT)begin:one
  palim_pvga1a_video_transport transport(.clk(clk),.reset_n(reset_n),.pixel_ce(pixel_ce),.sparse(selected_graphics && sparse),
   .source_valid(source_valid),.source_reserved(source_reserved),.source_addr(source_addr),
   .source_ready(ready),.source_rsp(rsp),.source_stored(stored),.source_data(data),
   .video_valid(video_valid),.video_reserved(video_reserved),.video_addr(video_addr),
   .video_ready(video_ready),.video_rsp(video_rsp),.video_data(video_data),
   .port_idle(port_idle),.gather_idle(gather_idle),.port_fault(port_fault),.gather_fault(gather_fault));
 end else begin:two
  wire port_valid,port_reserved,port_ready,port_rsp;wire [15:0] port_addr;wire [127:0] port_data;
  assign stored=1'b0;
  palim_pvga1a_video_port enabled_port(.clk(clk),.reset_n(reset_n),.pixel_ce(pixel_ce),
   .source_valid(source_valid),.source_reserved(source_reserved),.source_addr(source_addr),
   .source_ready(ready),.source_rsp(rsp),.source_data(data),
   .video_valid(port_valid),.video_reserved(port_reserved),.video_addr(port_addr),
   .video_ready(port_ready),.video_rsp(port_rsp),.video_data(port_data),.idle(port_idle),.fault(port_fault));
  palim_pvga1a_video_gather gather(.clk(clk),.reset_n(reset_n),.sparse(selected_graphics && sparse),
   .source_valid(port_valid),.source_reserved(port_reserved),.source_addr(port_addr),
   .source_ready(port_ready),.source_rsp(port_rsp),.source_data(port_data),
   .video_valid(video_valid),.video_reserved(video_reserved),.video_addr(video_addr),
   .video_ready(video_ready),.video_rsp(video_rsp),.video_data(video_data),.idle(gather_idle),.fault(gather_fault));
 end endgenerate
 palim_pvga1a_raster raster_unit(.clk(clk),.reset_n(engine_reset_n),.pixel_ce(pixel_ce),.run(run),.load_config(load_config),
  .graphics(selected_graphics),.crtc_config(crtc),.miscellaneous_output(misc),.clocking_mode(clock_mode),
  .character_dots(selected_graphics?4'd8:text_dots),.active_line(selected_graphics?graphics_active:text_active),.raster_out(raster));
 palim_pvga1a_text_engine #(.SHARED_RASTER(1),.SPLIT_ROW_CACHE(1),.ROW_CACHE_RAM_STYLE("M9K, no_rw_check"),.COMPACT_DISPLAY(COMPACT)) text_engine(
  .shared_raster(raster),.half_glyph_scan(1'b0),.raster_active_line(text_active),.raster_dots(text_dots),.clk(clk),.pixel_ce(pixel_ce),
  .reset_n(engine_reset_n && !selected_graphics),.run(run && !selected_graphics),.load_config(load_config),
  .crtc_config(crtc),.miscellaneous_output(misc),.clocking_mode(clock_mode),.font_a_offset(font_a),.font_b_offset(font_b),
  .pr1(pr1),.pr2(pr2),.pr3(pr3),.text_supported(1'b1),.blink_enabled(blink),.line_graphics_enabled(line_graphics),
  .horizontal_panning(hpan),.panning_compatibility(pan_compat),.ready(t_ready),.configured(t_config),.fault(t_fault),
  .video_valid(t_valid),.video_reserved(t_reserved),.video_addr(t_addr),.video_ready(ready && !selected_graphics),
  .video_rsp_valid(rsp && !selected_graphics),.video_rsp_rdata(data),.out_x(t_x),.out_y(t_y),.color_index(t_color),
  .out_visible(t_visible),.out_hs(t_hs),.out_vs(t_vs),.window_visible(t_window),.out_border(t_border));
 palim_pvga1a_graphics_engine #(.SHARED_RASTER(1),.WINDOW_RAM_DELAY(1),.COMPACT_DISPLAY(COMPACT)) graphics_engine(
  .video_rsp_stored(stored),.shared_raster(raster),.raster_active_line(graphics_active),.clk(clk),.pixel_ce(pixel_ce),
  .reset_n(engine_reset_n && selected_graphics),.run(run && selected_graphics),.load_config(load_config),
  .crtc_config(crtc),.miscellaneous_output(misc),.clocking_mode(clock_mode),.graphics_mode(graphics_mode),
  .pr1_high(pr1[7:6]),.pr3(pr3),.horizontal_panning(hpan),.graphics_supported(1'b1),.panning_compatibility(pan_compat),
  .full_rate(full_rate),.sparse_words(sparse),.ready(g_ready),.configured(g_config),.fault(g_fault),
  .video_valid(g_valid),.video_reserved(g_reserved),.video_addr(g_addr),.video_ready(ready && selected_graphics),
  .video_rsp_valid(rsp && selected_graphics),.video_rsp_rdata(data),.color_index(g_color),.packed_index(g_packed),
  .pixel_half(g_half),.out_visible(g_visible),.out_hs(g_hs),.out_vs(g_vs),.window_visible(g_window),.out_border(g_border),.out_x(g_x),.out_y(g_y));
 // packed_index is an output of the chip only at full rate (Attribute Controller, PR4 bit 0).
 assign outputs={raster,t_ready,t_config,t_fault,g_ready,g_config,g_fault,port_fault,gather_fault,port_idle,gather_idle,
  video_valid,video_reserved,video_addr,source_valid,source_reserved,source_addr,ready,rsp,
  t_color,t_visible,t_hs,t_vs,t_window,t_border,t_x,t_y,
  g_color,full_rate?g_packed:8'd0,g_half,g_visible,g_hs,g_vs,g_window,g_border,g_x,g_y};
endmodule

module compact_display_random_tb #(parameter integer ROUNDS=400,SEED=1);
 reg clk=0;always #5 clk=~clk;
 reg reset_n=0,engine_reset_n=0,run=0,load_config=0,selected_graphics=0,sparse=0,full_rate=0;
 reg [199:0] crtc=0;reg [7:0] misc=0,pr1=0,pr2=1,pr3=0;reg [5:0] clock_mode=1;reg [6:0] graphics_mode=0;
 reg [15:0] font_a=0,font_b=0;reg [3:0] hpan=0;reg blink=0,line_graphics=0,pan_compat=0;
 reg pixel_ce=0;reg video_ready=0,video_rsp=0;reg [127:0] video_data=0;
 wire video_valid[0:1],video_reserved[0:1],engine_ready[0:1],source_reserved[0:1],port_idle[0:1],gather_idle[0:1];
 wire [15:0] video_addr[0:1];wire [255:0] outputs[0:1];
 genvar s;
 generate for(s=0;s<2;s=s+1)begin:side
  compact_display_side #(.COMPACT(s)) path(.clk(clk),.reset_n(reset_n),.engine_reset_n(engine_reset_n),.pixel_ce(pixel_ce && reset_n),
   .run(run),.load_config(load_config),.selected_graphics(selected_graphics),.sparse(sparse),.full_rate(full_rate),
   .crtc(crtc),.misc(misc),.pr1(pr1),.pr2(pr2),.pr3(pr3),.clock_mode(clock_mode),.graphics_mode(graphics_mode),
   .font_a(font_a),.font_b(font_b),.hpan(hpan),.blink(blink),.line_graphics(line_graphics),.pan_compat(pan_compat),
   .video_ready(video_ready),.video_rsp(video_rsp),.video_data(video_data),
   .video_valid(video_valid[s]),.video_reserved(video_reserved[s]),.video_addr(video_addr[s]),
   .engine_ready(engine_ready[s]),.source_reserved(source_reserved[s]),.port_idle(port_idle[s]),.gather_idle(gather_idle[s]),.outputs(outputs[s]));
 end endgenerate
 integer seed=SEED;
 function automatic integer pick(input integer low,high);pick=low+$urandom_range(high-low);endfunction
 longint cycles=0,visible_dots=0,faulted=0,ran=0,starved=0,ran_graphics=0,clean_graphics=0,clean_text=0;
 // Every output on every clock.
 always @(negedge clk)begin
  cycles++;
  if(outputs[0]!==outputs[1])begin
   $display("MISMATCH cycle %0d bits %h graphics=%b sparse=%b full=%b",cycles,outputs[0]^outputs[1],selected_graphics,sparse,full_rate);
   $fatal(1,"compact display differs");
  end
  if(run && (outputs[0][27] || outputs[0][68]))visible_dots++;
 end
 // Pixel enables: every clock, every other clock, or an irregular pattern.
 integer ce_mode=0;reg ce_phase=0;
 always @(posedge clk)begin
  ce_phase<=!ce_phase;
  pixel_ce<=ce_mode==0?1'b1:ce_mode==1?!ce_phase:($urandom_range(99)<ce_mode);
 end
 // Video memory: one answer per accepted request, after a random wait.
 integer drain_chance=0,drain_limit=0;reg [4:0] drain_dot=0;longint drained=0,tight=0;
 // The answer has to be stored one clk or more before the engine is told; count the
 // quads shown from the first enable after that.
 reg told=0;
 always @(posedge clk)begin
  if(side[1].path.graphics_engine.compact.scanout.video_rsp_stored && side[1].path.graphics_engine.compact.scanout.response)$fatal(1,"stored with the response");
  if(pixel_ce && reset_n)told<=side[1].path.graphics_engine.compact.scanout.push && side[1].path.graphics_engine.compact.scanout.count==0;
  if(told && pixel_ce && side[1].path.graphics_engine.compact.scanout.pop)tight++;
 end
 integer ready_chance=100,delay_high=2,stall_chance=0,stall_low=40,stall_high=400,waiting=-1;reg [15:0] asked=0;reg [31:0] salt=0;
 function automatic [127:0] contents(input [15:0] address,input [31:0] key);
  contents={4{32'h9e3779b9*{16'h1234,address}^key^{address,address}}}^{key,~key,key<<7,key>>3}^(128'(address)<<40);
 endfunction
 always @(posedge clk)begin
  video_ready<=$urandom_range(99)<ready_chance;video_rsp<=0;
  if(!reset_n)waiting<=-1;
  else begin
   if(video_valid[0] && video_ready)begin
    asked<=video_addr[0];
    waiting<=$urandom_range(99)<stall_chance?pick(stall_low,stall_high):pick(0,delay_high);
    if(drain_chance!=0 && selected_graphics && $urandom_range(99)<drain_chance)begin
     waiting<=-2;drain_dot<=$urandom_range(3)==0?5'($urandom):5'(31-$urandom_range(7));drain_limit<=4000;
    end
   end
   // An answer held until the graphics queue is empty, then given at a chosen dot of the
   // quad on screen: it lands before, on or after the dot that needs it.
   if(waiting==-2)begin
    drain_limit<=drain_limit-1;
    if(drain_limit==0 || side[1].path.graphics_engine.compact.scanout.count==0 &&
       (side[1].path.graphics_engine.compact.scanout.delayed[4:0] | {full_rate,4'd0})==(drain_dot | {full_rate,4'd0}))begin waiting<=0;drained++;end
   end
   if(waiting==0)begin video_rsp<=1;video_data<=contents(asked,salt);waiting<=-1;end
   else if(waiting>0)waiting<=waiting-1;
  end
 end
 task automatic settings(input integer round);
  integer ht,hd,vt,vd,k,hb,hs,vs,vb;
  begin
   for(k=0;k<25;k=k+1)crtc[k*8+:8]=$urandom;
   if(round%10!=9)begin
    ht=pick(18,44);hd=pick(8,ht-6);vt=pick(14,60);vd=pick(4,vt-6);
    hb=pick(hd,ht-3);hs=pick(hd,ht-2);
    crtc[0*8+:8]=ht-5;crtc[1*8+:8]=hd-1;crtc[2*8+:8]=hb;
    crtc[3*8+:8]={1'b1,2'(round%7==0?pick(0,3):0),5'(hb+pick(1,ht-hd))};
    crtc[4*8+:8]=hs;crtc[5*8+:8]={1'b0,2'(round%5==0?pick(0,3):0),5'(hs+pick(1,5))};
    crtc[6*8+:8]=vt-2;crtc[7*8+:8]=round%11==0?8'h10:8'h00;
    crtc[8*8+:8]={1'b0,2'(pick(0,3)),5'(round%4==0?pick(0,3):0)};
    crtc[9*8+:8]={1'(round%6==0),1'b0,1'b0,5'(pick(0,round%3==0?15:7))};
    vs=pick(vd,vt-3);vb=pick(vd,vt-2);
    crtc[16*8+:8]=vs;crtc[17*8+:8]={4'h0,4'(vs+pick(1,4))};crtc[18*8+:8]=vd-1;
    crtc[19*8+:8]=pick(0,60);crtc[20*8+:8]=round%8==0?8'h40:8'h00|5'(pick(0,31));
    crtc[21*8+:8]=vb;crtc[22*8+:8]=vb+pick(0,vt-vd);
    crtc[23*8+:8]=round%13==0?$urandom:{1'b1,1'b1,1'b0,1'b0,1'b0,1'(round%9==0),2'b11};
    crtc[24*8+:8]=round%3==0?pick(0,vd):8'hff;
   end
   misc=$urandom;pr1=round%12==0?$urandom:8'h00;pr2=round%4==0?{2'b0,1'($urandom),2'(pick(0,3)),1'($urandom),2'b01}:8'h01;
   pr3=round%9==0?($urandom & 8'h1f):8'h00;
   selected_graphics=$urandom;
   clock_mode=round%14==0?$urandom:{1'b0,1'(round%5==1),1'b0,1'(round%5==2),1'b0,1'(selected_graphics?1:$urandom)};sparse=round%6==2;full_rate=round%7==3;
   graphics_mode={1'(round%3==1),1'(round%3==2),5'($urandom)};
   if(full_rate)graphics_mode[6]=1;
   if(!selected_graphics && round%10!=9 && round%8!=5)begin
    crtc[8*8+5+:2]=0;
    if(crtc[8*8+:5]>crtc[9*8+:5])crtc[8*8+:5]=crtc[9*8+:5];
   end
   font_a=$urandom;font_b=$urandom;hpan=round%3==0?pick(0,9):0;blink=$urandom;line_graphics=$urandom;pan_compat=$urandom;
   ce_mode=round%5==0?1:round%5==3?pick(30,95):0;
   ready_chance=round%4==1?pick(20,90):100;delay_high=round%3==0?0:pick(1,12);stall_chance=round%4==2?pick(1,6):round%4==3?pick(2,25):0;
   // Long waits of any length, or waits that end close to the dot that needs the answer.
   stall_low=round%4==3?pick(20,170):40;stall_high=round%4==3?stall_low+pick(0,8):400;
   drain_chance=round%4==3 || round%8==1?pick(5,60):0;
   salt=$urandom;
  end
 endtask
 task automatic live_change;
  begin
   case($urandom_range(7))
    0:crtc[12*8+:16]=$urandom;
    1:crtc[10*8+:16]=$urandom;
    2:crtc[14*8+:16]=$urandom;
    3:hpan=pick(0,9);
    4:if(selected_graphics || $urandom_range(9)==0)crtc[8*8+5+:2]=$urandom;
    5:begin blink=$urandom;line_graphics=$urandom;pan_compat=$urandom;end
    6:pr2[2]=!pr2[2];
    default:begin font_a=$urandom;font_b=$urandom;end
   endcase
  end
 endtask
 integer round,n,limit;
 initial begin
  if($value$plusargs("seed=%d",seed))$display("seed %0d",seed);
  if($urandom(seed)==0)seed=seed+1;
  repeat(5)@(posedge clk);reset_n=1;
  for(round=0;round<ROUNDS;round=round+1)begin
   // The settings change with the engines in reset, as the snapshot of the video top does.
   @(posedge clk);engine_reset_n<=0;run<=0;load_config<=0;
   repeat(2)@(posedge clk);
   settings(round);
   repeat(pick(2,6))@(posedge clk);
   engine_reset_n<=1;@(posedge clk);while(!pixel_ce)@(posedge clk);
   load_config<=1;@(posedge clk);while(!pixel_ce)@(posedge clk);
   load_config<=0;
   limit=20000;
   @(posedge clk);
   while(limit>0 && !(engine_ready[0] && pixel_ce))begin @(posedge clk);limit=limit-1;end
   if(limit>0)begin
    ran++;run<=1;
    n=pick(1,4)*(({24'b0,crtc[7:0]}+5)*9)*(({24'b0,crtc[6*8+:8]}+2+(crtc[7*8]?256:0))*(crtc[23*8+2]?2:1))*(ce_mode==1?2:1);
    if(n>400000)n=400000;
    while(n>0)begin
     @(posedge clk);n=n-1;
     if($urandom_range(2999)==0)live_change;
    end
    if(outputs[0][115] || outputs[0][118])faulted++;else if(selected_graphics)clean_graphics++;else clean_text++;
    if(selected_graphics)ran_graphics++;
    if(stall_chance!=0)starved++;
   end
   run<=0;limit=3000;
   @(posedge clk);
   while(limit>0 && !(!source_reserved[0] && port_idle[0] && gather_idle[0]))begin @(posedge clk);limit=limit-1;end
   if(limit==0)begin reset_n<=0;engine_reset_n<=0;repeat(3)@(posedge clk);reset_n<=1;end
  end
  $display("PASS compact display random rounds=%0d ran=%0d faulted=%0d starved=%0d cycles=%0d visible=%0d",ROUNDS,ran,faulted,starved,cycles,visible_dots);
  $display("drained=%0d tight=%0d",drained,tight);
  $display("graphics rounds=%0d without fault: graphics=%0d text=%0d",ran_graphics,clean_graphics,clean_text);
  $finish;
 end
endmodule
