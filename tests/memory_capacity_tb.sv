// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Authored exhaustive storage/host regression; no firmware or imported media.
module memory_capacity_tb #(parameter MEMORY_BYTES=524288);
 localparam AW=$clog2(MEMORY_BYTES/4), WORDS=MEMORY_BYTES/4;
 reg clk=0;always #5 clk=~clk;
 reg reset_n=0,req_valid=0,req_io=1,req_write=0;
 reg [19:0] req_addr=0;reg [7:0] req_wdata=0;
 wire req_ready,rsp_valid,rsp_error,rsp_unclaimed;wire [7:0] rsp_rdata;
 wire backend_valid,backend_write,backend_ready,backend_rsp,backend_error;
 wire [AW-1:0] backend_addr;wire [31:0] backend_wdata,backend_rdata;wire [3:0] backend_mask;
 wire native_ready,native_error;reg inject_error=0,allow_backend=1;
 assign backend_ready=native_ready && allow_backend;
 assign backend_error=native_error || (inject_error && backend_rsp);
 wire [7:0] pr1,pr3;wire [6:0] pr0a,pr0b;
 palim_pvga1a_extension_host #(.MEMORY_BYTES(MEMORY_BYTES)) host(
  .clk(clk),.reset_n(reset_n),.req_valid(req_valid),.req_io(req_io),.req_write(req_write),
  .req_addr(req_addr),.req_wdata(req_wdata),.req_ready(req_ready),.rsp_valid(rsp_valid),.rsp_error(rsp_error),.rsp_rdata(rsp_rdata),.req_memory_claimed(),.rsp_unclaimed(rsp_unclaimed),
  .backend_valid(backend_valid),.backend_write(backend_write),.backend_ready(backend_ready),.backend_addr(backend_addr),
  .backend_wdata(backend_wdata),.backend_mask(backend_mask),.backend_rsp(backend_rsp),.backend_error(backend_error),.backend_rdata(backend_rdata),
  .latches(),.crtc_config(),.miscellaneous_output(),.font_a_offset(),.font_b_offset(),.clocking_mode(),.memory_mode(),
  .pr1(pr1),.pr2(),.pr3(pr3),.pr4(),.pr0a(pr0a),.pr0b(pr0b),.gc_miscellaneous(),.graphics_mode());
 reg video_valid=0;reg [AW-1:0] video_addr=0;
 wire video_ready,video_rsp_valid,bridge_idle;wire [127:0] video_rsp_rdata;
 palim_pvga1a_vram_bram #(.MEMORY_BYTES(MEMORY_BYTES)) memory(
  .clk(clk),.reset_n(reset_n),.initialized(1'b1),.bridge_idle(bridge_idle),
  .cpu_valid(backend_valid && allow_backend),.cpu_write(backend_write),.cpu_addr(backend_addr),.cpu_wdata(backend_wdata),.cpu_wmask(backend_mask),
  .cpu_ready(native_ready),.cpu_rsp_valid(backend_rsp),.cpu_rsp_error(native_error),.cpu_rsp_rdata(backend_rdata),
  .video_valid(video_valid),.video_reserved(video_valid),.video_addr(video_addr),.video_ready(video_ready),.video_rsp_valid(video_rsp_valid),.video_rsp_rdata(video_rsp_rdata),
  .video_word_valid(),.video_word_index(),.video_word_data(),.request(),.write(),.word_address(),.write_data(),.byte_mask(),
  .ready(1'b0),.done(1'b0),.read_valid(1'b0),.read_index(3'd0),.read_quad_valid(1'b0),.read_quad_data(128'd0),.read_data(16'd0));
 integer transactions=0,accepted=0,write_count=0,read_count=0;
 always @(posedge clk)if(reset_n && backend_valid && backend_ready)begin
  accepted++;if(backend_write)write_count++;else read_count++;
 end
 task bus(input bit io,w,input [19:0] addr,input [7:0] data,input bit error,input bit compare,input [7:0] want);
  integer timeout;
  @(negedge clk);req_valid=1;req_io=io;req_write=w;req_addr=addr;req_wdata=data;
  timeout=0;while(!req_ready)begin @(negedge clk);if(timeout++>200)$fatal(1,"host ready timeout");end
  @(negedge clk);req_valid=0;timeout=0;
  while(!rsp_valid)begin @(negedge clk);if(timeout++>200)$fatal(1,"host response timeout");end
  if(rsp_unclaimed)$fatal(1,"bus %h was not claimed",addr);
  if(rsp_error!==error || (compare && rsp_rdata!==want))$fatal(1,"bus %h w=%b error=%b/%b data=%h/%h PR1=%h PR0=%h",addr,w,rsp_error,error,rsp_rdata,want,pr1,pr0a);
  transactions++;@(negedge clk);
 endtask
 task pair(input [19:0] port,input [7:0] index,data);
  bus(1,1,port,index,0,0,0);bus(1,1,port+1,data,0,0,0);
 endtask
 function [7:0] pattern(input integer addr,plane);
  pattern=8'((addr*13)^(addr>>8)^((addr>>16)*71)^(plane*53));
 endfunction
 task page(input integer addr);
  // Independent linear address oracle: PR0 counts 4 KiB pages from A0000h,
  // video address 0; an unsigned addition before capacity wrap.
  pair(20'h3ce,9,8'((addr/4096)&((WORDS/4096)-1)));
 endtask
 task read_quad(input integer addr);
  integer timeout;
  @(negedge clk);video_addr=AW'(addr);video_valid=1;timeout=0;
  while(!video_ready)begin @(negedge clk);if(timeout++>30)$fatal(1,"video ready timeout");end
  @(negedge clk);video_valid=0;
  while(!video_rsp_valid)begin @(negedge clk);if(timeout++>30)$fatal(1,"video response timeout");end
  for(integer w=0;w<4;w++)for(integer p=0;p<4;p++)
   if(video_rsp_rdata[w*32+p*8+:8]!==pattern(addr+w,p))$fatal(1,"quad alias %h word=%0d plane=%0d",addr,w,p);
  @(negedge clk);
 endtask
 integer before_count;
 localparam [7:0] SIZE=MEMORY_BYTES==1048576?8'hc0:MEMORY_BYTES==524288?8'h80:8'h00;
 initial begin
  repeat(3)@(negedge clk);reset_n=1;
  bus(1,1,20'h3c2,8'h63,0,0,0);pair(20'h3ce,15,5);pair(20'h3ce,11,SIZE);
  pair(20'h3c4,4,6);pair(20'h3ce,6,5);pair(20'h3ce,8,255);
  for(integer p=0;p<4;p++)begin
   pair(20'h3c4,2,8'(1<<p));
   for(integer a=0;a<WORDS;a++)begin
    if((a&4095)==0)page(a);
    bus(0,1,20'ha0000+20'(a&4095),pattern(a,p),0,0,0);
   end
  end
  // All banks are written before any read, exposing high-to-low aliasing.
  for(integer p=0;p<4;p++)begin
   pair(20'h3ce,4,8'(p));
   for(integer a=0;a<WORDS;a++)begin
    if((a&4095)==0)page(a);
    bus(0,0,20'ha0000+20'(a&4095),0,0,1,pattern(a,p));
   end
  end
  for(integer a=0;a<WORDS;a+=4096)begin read_quad(a);read_quad(a+4092);end
  // Concurrent CPU write and display read of the final quad must stall the
  // display for the collision, then return the committed bytes from all lanes.
  page(WORDS-4096);pair(20'h3c4,2,1);
  fork
   bus(0,1,20'ha0ffc,pattern(WORDS-4,0),0,0,0);
   begin
    wait(backend_valid && backend_write);@(negedge clk);
    video_addr=AW'(WORDS-4);video_valid=1;
    #1;if(video_ready)$fatal(1,"same high-quad collision was not stalled");
    @(negedge clk);while(!video_ready)@(negedge clk);
    @(negedge clk);video_valid=0;while(!video_rsp_valid)@(negedge clk);
    for(integer w=0;w<4;w++)for(integer p=0;p<4;p++)
     if(video_rsp_rdata[w*32+p*8+:8]!==pattern(WORDS-4+w,p))$fatal(1,"collision read corrupt");
    @(negedge clk);
   end
  join
  // PR0B chooses the lower half using the original A15, not the banked bit.
  pair(20'h3ce,11,SIZE|8);pair(20'h3ce,10,1);pair(20'h3ce,9,2);pair(20'h3ce,4,0);
  bus(0,0,20'ha0000,0,0,1,pattern(4096%WORDS,0));
  bus(0,0,20'ha8000,0,0,1,pattern((32768+8192)%WORDS,0));
  pair(20'h3ce,11,SIZE);page(0);
  // Keep ambiguous PR0 bit6 and unsupported capacities/formats out of RAM.
  before_count=accepted;pair(20'h3ce,9,64);bus(0,1,20'ha0000,8'hff,1,0,0);
  if(accepted!=before_count)$fatal(1,"rejected PR0 reached RAM");page(0);
  if(MEMORY_BYTES<1048576)begin
   pair(20'h3ce,11,8'hc0);before_count=accepted;bus(0,1,20'ha0000,8'hff,1,0,0);
   if(accepted!=before_count)$fatal(1,"oversize PR1 reached RAM");pair(20'h3ce,11,SIZE);
  end
  if(MEMORY_BYTES>262144)begin
   // Verify each admitted bank and aperture lane against independently
   // initialized byte-planar contents. MA low page bits may not disappear.
   for(integer fmt=1;fmt<=2;fmt++)begin
    pair(20'h3c4,4,fmt==1?2:14);pair(20'h3ce,5,fmt==1?16:0);pair(20'h3ce,6,fmt==1?7:5);
    for(integer bank=0;bank<64;bank++)begin
     pair(20'h3ce,9,8'(bank));
     for(integer off=0;off<65536;off+=257)begin
      automatic integer a=bank*4096+off;
      automatic integer span=MEMORY_BYTES==524288?65536:262144;
      automatic integer shift=fmt==1?1:2;
      automatic integer ma=(a/(1<<shift))%(span/(1<<shift))*(1<<shift)+(a/(span))% (1<<shift);
      automatic integer lane=fmt==1?off%2:off%4;
      if(MEMORY_BYTES==524288)ma+=((a/(65536*(1<<shift)))%2)*65536;
      pair(20'h3ce,4,0);bus(0,0,20'ha0000+20'(off),0,0,1,pattern(ma,lane));
      if(fmt==1)begin pair(20'h3ce,4,2);bus(0,0,20'ha0000+20'(off),0,0,1,pattern(ma,lane+2));end
     end
    end
   end
   // Mixed chain4 and odd/even remains excluded.
   pair(20'h3ce,6,7);before_count=accepted;bus(0,1,20'ha0000,8'hff,1,0,0);
   if(accepted!=before_count)$fatal(1,"mixed chain4 reached RAM");
   pair(20'h3c4,4,6);pair(20'h3ce,5,0);pair(20'h3ce,6,5);pair(20'h3ce,4,0);
  end
  // Hold a real high address under backpressure, then cancel by reset.
  page(WORDS-4096);allow_backend=0;
  @(negedge clk);req_io=0;req_write=0;req_addr=20'ha0ffc;req_valid=1;
  while(!req_ready)@(negedge clk);
  @(negedge clk);req_valid=0;wait(backend_valid);
  repeat(8)begin @(negedge clk);if(backend_addr!=AW'(WORDS-4) || !backend_valid || backend_write)$fatal(1,"stalled high address lost");end
  reset_n=0;repeat(3)@(negedge clk);
  if(backend_valid || backend_rsp || video_rsp_valid)$fatal(1,"reset did not cancel pending transaction");
  allow_backend=1;reset_n=1;repeat(3)@(negedge clk);
  if(pr1!=0 || pr0a!=0 || pr0b!=0)$fatal(1,"PR reset state");
  read_quad(WORDS-4); // RAM payload survives; only control state resets.
  $display("PASS capacity=%0d bytes: %0d host transactions, %0d writes, %0d reads; all planes/banks, quad boundaries, guards, stall and reset",MEMORY_BYTES,transactions,write_count,read_count);
  $finish;
 end
 initial begin #1000000000;$fatal(1,"capacity watchdog");end
endmodule
