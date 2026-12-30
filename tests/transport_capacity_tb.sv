// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
module transport_capacity_tb #(parameter MEMORY_BYTES=1048576);
 localparam AW=$clog2(MEMORY_BYTES/4);
 reg clk=0;always #5 clk=~clk;
 reg reset_n=0,pixel_ce=0,source_valid=0,source_reserved=0,sparse=0;
 reg [1:0] organization=0,display_format=0;
 reg [AW-1:0] source_addr=0;
 wire source_ready,source_rsp;wire [127:0] source_data;
 wire port_valid,port_reserved,port_ready,port_rsp,port_idle,port_fault;
 wire [AW-1:0] port_addr;wire [127:0] port_data;
 wire video_valid,video_reserved,gather_idle,gather_fault;
 wire [AW-1:0] video_addr;reg video_ready=0,video_rsp=0;reg [127:0] video_data=0;
 palim_pvga1a_video_port #(.MEMORY_BYTES(MEMORY_BYTES)) port(
  .clk(clk),.reset_n(reset_n),.pixel_ce(pixel_ce),.source_valid(source_valid),.source_reserved(source_reserved),.source_addr(source_addr),
  .source_ready(source_ready),.source_rsp(source_rsp),.source_data(source_data),
  .video_valid(port_valid),.video_reserved(port_reserved),.video_addr(port_addr),.video_ready(port_ready),.video_rsp(port_rsp),.video_data(port_data),.idle(port_idle),.fault(port_fault),.source_font(1'b0),.video_font());
 palim_pvga1a_video_gather #(.MEMORY_BYTES(MEMORY_BYTES)) gather(
  .clk(clk),.reset_n(reset_n),.sparse(sparse),.organization(organization),.display_format(display_format),
  .source_valid(port_valid),.source_reserved(port_reserved),.source_addr(port_addr),.source_ready(port_ready),.source_rsp(port_rsp),.source_data(port_data),
  .video_valid(video_valid),.video_reserved(video_reserved),.video_addr(video_addr),.video_ready(video_ready),.video_rsp(video_rsp),.video_data(video_data),.idle(gather_idle),.fault(gather_fault),.source_font(1'b0),.video_font());
 task reset;
  @(negedge clk);reset_n=0;source_valid=0;source_reserved=0;video_ready=0;video_rsp=0;pixel_ce=0;
  repeat(3)@(negedge clk);reset_n=1;
 endtask
 // Arithmetic oracle from the printed CRT table; no DUT mapping function.
 function integer raw_ma(input integer ca,fmt,org);
  integer bits,span,bank;
  begin
   bits=fmt==1?1:2;span=org==2?65536:262144;
   bank=org==2?(ca/65536)%2:0;
   raw_ma=bank*span+((ca*(1<<bits))%span)+(ca%span)/(span/(1<<bits));
  end
 endfunction
 function [31:0] memory_word(input integer ma);
  memory_word=32'had000000 ^ (32'(ma)*32'h1021);
 endfunction
 task request(input integer addr,input bit sp,input integer org);
  @(negedge clk);pixel_ce=1;source_valid=1;source_reserved=1;source_addr=AW'(addr);sparse=sp;organization=2'(org);
  #1;
  while(!source_ready)@(negedge clk);
  @(negedge clk);source_valid=0;pixel_ce=0;
  wait(video_valid);@(negedge clk);
 endtask
 task respond(input integer addr,input [127:0] data);
  if(!video_valid || video_addr!==AW'(addr))$fatal(1,"address truncated/wrapped incorrectly: %h / %h",video_addr,addr);
  repeat(5)begin @(negedge clk);if(!video_valid || video_addr!==AW'(addr))$fatal(1,"stalled address changed");end
  video_ready=1;@(negedge clk);video_ready=0;
  repeat(3)@(negedge clk);video_rsp=1;video_data=data;@(negedge clk);video_rsp=0;
 endtask
 task consume(input [127:0] expected);
  wait(port.state==3);repeat(5)begin @(negedge clk);if(source_rsp || source_data!==expected)$fatal(1,"pixel-off retention");end
  pixel_ce=1;#1;if(!source_rsp || source_data!==expected)$fatal(1,"response not held until pixel CE");
  @(negedge clk);pixel_ce=0;source_reserved=0;
  if(port_fault || gather_fault)$fatal(1,"transport fault");
 endtask
 integer checks=0;
 initial begin
  reset();
  for(integer org=0;org<4;org++)if(org<2 || (org==2 && MEMORY_BYTES>=524288) || MEMORY_BYTES==1048576)begin
   automatic integer words=org<2?65536:org==2?131072:262144;
   // Carry above the selected organization must wrap, not leak into the
   // larger physical allocation. Sparse second responses wrap as well.
   request(words-4,0,org);respond(words-4,128'h1234);consume(128'h1234);checks++;
   request(words,0,org);respond(0,128'h5678);consume(128'h5678);checks++;
   request(words/2-2,1,org);
   // A mode write while a packet is pending must not change its mask.
   organization=3;
   respond(words-4,{32'd3,32'd2,32'd1,32'd0});wait(video_valid);@(negedge clk);
   respond(0,{32'd7,32'd6,32'd5,32'd4});consume({32'd6,32'd4,32'd2,32'd0});checks++;
  end
  for(integer org=2;org<4;org++)if((org==2 && MEMORY_BYTES>=524288) || MEMORY_BYTES==1048576)begin
   automatic integer words=org==2?131072:262144;
   for(integer fmt=1;fmt<=2;fmt++)for(integer testno=0;testno<6;testno++)begin
    automatic integer base=testno==0?0:testno==1?32764:testno==2?65532:testno==3?65536:testno==4?words-4:words;
    reg [127:0] expected,data;
    display_format=2'(fmt);request(base,0,org);
    // Change both live controls after admission; the whole packet must use
    // its original format, bank and organization until all responses drain.
    organization=0;display_format=0;expected=0;
    for(integer w=0;w<4;w++)expected[w*32+:32]=memory_word(raw_ma((base+w)%words,fmt,org));
    for(integer w=0;w<4;w+=fmt==1?2:1)begin
     automatic integer address=(raw_ma((base+w)%words,fmt,org)/4)*4;
     for(integer n=0;n<4;n++)data[n*32+:32]=memory_word(address+n);
     wait(video_valid);@(negedge clk);respond(address,data);
    end
    consume(expected);checks++;
   end
   display_format=2;request(words-4,0,org);
   respond((raw_ma(words-4,2,org)/4)*4,128'h9876);
   reset();display_format=0;
   if(video_valid || source_rsp || !port_idle || !gather_idle)$fatal(1,"reset leaves partial extended packet");
  end
  request(MEMORY_BYTES/4-4,0,MEMORY_BYTES==1048576?3:MEMORY_BYTES==524288?2:0);
  reset();if(video_valid || source_rsp || !port_idle || !gather_idle)$fatal(1,"reset leaves pending packet");
  @(negedge clk);video_rsp=1;@(negedge clk);video_rsp=0;
  if(!gather_fault)$fatal(1,"unexpected response not detected");
  $display("PASS transport capacity=%0d checks=%0d: high bits, stalls, CE hold, organization wrap, split response, mode change, reset, unexpected response",MEMORY_BYTES,checks);
  $finish;
 end
 initial begin #1000000;$fatal(1,"transport watchdog port=%0d gather=%0d checks=%0d",port.state,gather.state,checks);end
endmodule
