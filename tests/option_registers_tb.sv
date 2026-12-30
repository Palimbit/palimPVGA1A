// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Authored host-register check of the selectable chip-behaviour options of the
// 256 KiB profile. Every expectation is stated for both settings of an option,
// so the default build must keep rejecting what the option admits.
// No firmware or imported media; the backend is a plain 64K x 32-bit array.
module option_registers_tb #(parameter PR1_ADDRESSING_ONLY=0,PR0_SEVEN_BIT_OFFSET=0,LOCKED_PR_READABLE=0,
  parameter [3:0] RESET_PR5_STATUS=0);
 reg clk=0;always #5 clk=~clk;
 reg reset_n=0,req_valid=0,req_io=1,req_write=0;
 reg [19:0] req_addr=0;reg [7:0] req_wdata=0;
 wire req_ready,rsp_valid,rsp_error,rsp_unclaimed,req_memory_claimed;wire [7:0] rsp_rdata;
 reg expect_unclaimed=0;
 wire backend_valid,backend_write;wire [15:0] backend_addr;wire [31:0] backend_wdata;wire [3:0] backend_mask;
 reg backend_rsp=0;reg [31:0] backend_rdata=0;
 wire [7:0] pr1,pr2;wire [6:0] pr0a,pr0b;
 palim_pvga1a_extension_host #(.PR1_ADDRESSING_ONLY(PR1_ADDRESSING_ONLY),.PR0_SEVEN_BIT_OFFSET(PR0_SEVEN_BIT_OFFSET),
   .LOCKED_PR_READABLE(LOCKED_PR_READABLE),.RESET_PR5_STATUS(RESET_PR5_STATUS)) host(
  .clk(clk),.reset_n(reset_n),.req_valid(req_valid),.req_io(req_io),.req_write(req_write),
  .req_addr(req_addr),.req_wdata(req_wdata),.req_ready(req_ready),.rsp_valid(rsp_valid),.rsp_error(rsp_error),.rsp_rdata(rsp_rdata),.req_memory_claimed(req_memory_claimed),.rsp_unclaimed(rsp_unclaimed),
  .backend_valid(backend_valid),.backend_write(backend_write),.backend_ready(1'b1),.backend_addr(backend_addr),
  .backend_wdata(backend_wdata),.backend_mask(backend_mask),.backend_rsp(backend_rsp),.backend_error(1'b0),.backend_rdata(backend_rdata),
  .latches(),.crtc_config(),.miscellaneous_output(),.font_a_offset(),.font_b_offset(),.clocking_mode(),.memory_mode(),
  .pr1(pr1),.pr2(pr2),.pr3(),.pr4(),.pr0a(pr0a),.pr0b(pr0b),.gc_miscellaneous(),.graphics_mode(),.shadow_state());
 reg [31:0] ram[0:65535];
 integer accepted=0,transactions=0;reg [15:0] last_addr=0;
 always @(posedge clk)begin
  backend_rsp<=reset_n && backend_valid;
  if(reset_n && backend_valid)begin
   accepted<=accepted+1;last_addr<=backend_addr;backend_rdata<=ram[backend_addr];
   if(backend_write)for(integer n=0;n<4;n++)if(backend_mask[n])ram[backend_addr][n*8+:8]<=backend_wdata[n*8+:8];
  end
 end
 task bus(input bit io,w,input [19:0] addr,input [7:0] data,input bit error,input bit compare,input [7:0] want);
  integer timeout;
  @(negedge clk);req_valid=1;req_io=io;req_write=w;req_addr=addr;req_wdata=data;
  timeout=0;while(!req_ready)begin @(negedge clk);if(timeout++>200)$fatal(1,"host ready timeout");end
  @(negedge clk);req_valid=0;timeout=0;
  while(!rsp_valid)begin @(negedge clk);if(timeout++>200)$fatal(1,"host response timeout");end
  if(rsp_unclaimed!==expect_unclaimed)$fatal(1,"bus %h io=%b w=%b unclaimed=%b want %b",addr,io,w,rsp_unclaimed,expect_unclaimed);
  if(rsp_error!==error || (compare && rsp_rdata!==want))
   $fatal(1,"bus %h io=%b w=%b error=%b want %b data=%h want %h PR1=%h PR0A=%h",addr,io,w,rsp_error,error,rsp_rdata,want,pr1,pr0a);
  transactions++;@(negedge clk);
 endtask
 task pair(input [19:0] port,input [7:0] index,data);
  bus(1,1,port,index,0,0,0);bus(1,1,port+1,data,0,0,0);
 endtask
 function [7:0] pattern(input integer offset);
  pattern=8'((offset*29)^(offset>>7)^8'h3c);
 endfunction
 integer reached;
 // A memory access that the selected build must refuse without reaching RAM.
 task refused(input [19:0] addr);
  reached=accepted;bus(0,1,addr,8'hee,1,0,0);bus(0,0,addr,0,1,1,8'hff);
  if(accepted!=reached)$fatal(1,"refused access %h reached RAM",addr);
 endtask
 // A memory access that the chip does not decode: no error, the placeholder
 // FF on a read, nothing reaches RAM and a write is lost.
 task unclaimed(input [19:0] addr);
  reached=accepted;expect_unclaimed=1;
  @(negedge clk);req_io=0;req_addr=addr;#1;
  if(req_memory_claimed)$fatal(1,"address %h is reported as claimed before the request",addr);
  bus(0,1,addr,8'hee,0,0,0);bus(0,0,addr,0,0,1,8'hff);expect_unclaimed=0;
  if(accepted!=reached)$fatal(1,"unclaimed access %h reached RAM",addr);
 endtask
 initial begin
  for(integer n=0;n<65536;n++)ram[n]=0;
  repeat(3)@(negedge clk);reset_n=1;
  bus(1,1,20'h3c2,8'h63,0,0,0);
  // PR5 is always readable: reset status bits, a zero bit and the lock key.
  bus(1,1,20'h3ce,15,0,0,0);bus(1,0,20'h3cf,0,0,1,{RESET_PR5_STATUS,4'b0000});
  // Locked extensions. Writes are refused in both builds and change nothing.
  bus(1,1,20'h3ce,12,0,0,0);bus(1,1,20'h3cf,8'h25,1,0,0);
  if(pr2!==8'h00)$fatal(1,"locked PR2 write took effect");
  if(LOCKED_PR_READABLE)bus(1,0,20'h3cf,0,0,1,8'h00);else bus(1,0,20'h3cf,0,1,1,8'hff);
  pair(20'h3ce,15,5);pair(20'h3ce,12,8'h25);bus(1,0,20'h3cf,0,0,1,8'h25);
  pair(20'h3ce,15,0);bus(1,1,20'h3ce,12,0,0,0);
  if(LOCKED_PR_READABLE)bus(1,0,20'h3cf,0,0,1,8'h25);else bus(1,0,20'h3cf,0,1,1,8'hff);
  bus(1,1,20'h3cf,8'hff,1,0,0);
  if(pr2!==8'h25)$fatal(1,"locked PR2 write replaced the stored value");
  for(integer index=9;index<=14;index++)begin
   bus(1,1,20'h3ce,8'(index),0,0,0);
   if(LOCKED_PR_READABLE)bus(1,0,20'h3cf,0,0,index==12,8'h25);else bus(1,0,20'h3cf,0,1,1,8'hff);
  end
  pair(20'h3ce,15,5);pair(20'h3ce,12,0);
  $display("PASS locked extension registers readable=%0d",LOCKED_PR_READABLE);
  // Byte-planar A0000 aperture, all planes written, plane 0 read.
  pair(20'h3c4,4,6);pair(20'h3c4,2,15);pair(20'h3ce,6,5);pair(20'h3ce,8,255);pair(20'h3ce,4,0);
  pair(20'h3ce,11,8'h00);
  for(integer offset=0;offset<65536;offset+=251)begin
   bus(0,1,20'ha0000+20'(offset),pattern(offset),0,0,0);
   if(last_addr!==16'(offset))$fatal(1,"256 KiB byte address %h stored at %h",offset,last_addr);
  end
  // PR1[7:6]: the installed memory is 256 KiB. The default refuses the 512 KiB
  // and 1 MiB organizations. PR1_ADDRESSING_ONLY decodes them with the chip
  // tables; in byte format the low sixteen MA bits equal the CPU offset, so
  // every organization reaches the bytes written above.
  for(integer size=1;size<4;size++)begin
   pair(20'h3ce,11,8'(size<<6));
   if(size<2 || PR1_ADDRESSING_ONLY)begin
    for(integer offset=0;offset<65536;offset+=251)begin
     bus(0,0,20'ha0000+20'(offset),0,0,1,pattern(offset));
     if(last_addr!==16'(offset))$fatal(1,"PR1=%0d byte address %h read from %h",size,offset,last_addr);
    end
   end else begin refused(20'ha0000);refused(20'ha1234);refused(20'haffff);end
  end
  // B8000 aperture: same rule for the 32 KiB text window.
  pair(20'h3ce,6,8'h0c);
  for(integer size=0;size<4;size++)begin
   pair(20'h3ce,11,8'(size<<6));
   if(size==0 || PR1_ADDRESSING_ONLY)begin
    bus(0,0,20'hb8000+20'd502,0,0,1,pattern(502));
    if(last_addr!==16'd502)$fatal(1,"PR1=%0d B8000 address stored at %h",size,last_addr);
   end else refused(20'hb8000+20'd502);
  end
  pair(20'h3ce,6,5);pair(20'h3ce,11,8'h00);
  $display("PASS PR1 organizations addressing_only=%0d",PR1_ADDRESSING_ONLY);
  // PR0A bit 6 and a page sum carrying into bit 19. 64 pages are 256 KiB, so
  // with the option PR0A=41h addresses the same byte as PR0A=01h, and AF000
  // (window page Fh) + 7Fh = page 8Eh, which 256 KiB stores as page 0Eh, the
  // page of AE000 with PR0A=00h. The default refuses both cases.
  pair(20'h3ce,9,8'h01);bus(0,1,20'ha0100,8'h5a,0,0,0);
  if(last_addr!==16'h1100)$fatal(1,"PR0A=01 stored at %h",last_addr);
  pair(20'h3ce,9,8'h41);
  if(PR0_SEVEN_BIT_OFFSET)begin
   bus(0,0,20'ha0100,0,0,1,8'h5a);
   if(last_addr!==16'h1100)$fatal(1,"PR0A=41 read from %h",last_addr);
  end else refused(20'ha0100);
  pair(20'h3ce,9,8'h00);bus(0,1,20'hae004,8'ha7,0,0,0);
  if(last_addr!==16'he004)$fatal(1,"AE004 stored at %h",last_addr);
  pair(20'h3ce,9,8'h7f);
  if(PR0_SEVEN_BIT_OFFSET)begin
   bus(0,0,20'haf004,0,0,1,8'ha7);
   if(last_addr!==16'he004)$fatal(1,"wrapped page read from %h",last_addr);
  end else refused(20'haf004);
  // Offsets without bit 6 or carry are unaffected by the option.
  pair(20'h3ce,9,8'h3f);bus(0,1,20'ha0008,8'h11,0,0,0);
  if(last_addr!==16'hf008)$fatal(1,"PR0A=3F stored at %h",last_addr);
  pair(20'h3ce,9,8'h00);bus(0,0,20'haf008,0,0,1,8'h11);
  $display("PASS PR0 offsets seven_bit=%0d",PR0_SEVEN_BIT_OFFSET);
  // Video RAM claim. Miscellaneous Output bit 1 = 0 disables CPU access to
  // the video RAM (datasheet 19-47); Graphics Miscellaneous bits 3:2 select
  // the decoded range (19-70). Outside both the chip does not answer. The
  // rule does not depend on the build options.
  pair(20'h3ce,9,8'h00);pair(20'h3ce,6,5);bus(0,1,20'ha0010,8'h77,0,0,0);
  bus(1,1,20'h3c2,8'h61,0,0,0);
  unclaimed(20'ha0010);unclaimed(20'hb8000);unclaimed(20'hb0000);
  bus(1,1,20'h3c2,8'h63,0,0,0);bus(0,0,20'ha0010,0,0,1,8'h77);
  // 01: A0000-AFFFF only.
  unclaimed(20'h9ffff);unclaimed(20'hb0000);unclaimed(20'hb8000);unclaimed(20'hbffff);unclaimed(20'hc0000);
  bus(0,0,20'haffff,0,0,0,0);
  // 10: B0000-B7FFF only.
  pair(20'h3ce,6,8'h08);
  unclaimed(20'ha0010);unclaimed(20'haffff);unclaimed(20'hb8000);unclaimed(20'hc0000);
  bus(0,0,20'hb0000,0,0,0,0);bus(0,0,20'hb7fff,0,0,0,0);
  // 11: B8000-BFFFF only.
  pair(20'h3ce,6,8'h0c);
  unclaimed(20'ha0010);unclaimed(20'hb0000);unclaimed(20'hb7fff);unclaimed(20'hc0000);
  bus(0,0,20'hb8000,0,0,0,0);bus(0,0,20'hbffff,0,0,0,0);
  // 00: A0000-BFFFF. In byte format with 256 KiB, MA15-0 are A15-0 (19-87),
  // so the upper half reaches the bytes of the lower one.
  pair(20'h3ce,6,8'h01);
  unclaimed(20'h9ffff);unclaimed(20'hc0000);
  bus(0,0,20'ha0010,0,0,1,8'h77);bus(0,0,20'hb0010,0,0,1,8'h77);
  bus(0,1,20'hbffff,8'h99,0,0,0);if(last_addr!==16'hffff)$fatal(1,"BFFFF stored at %h",last_addr);
  bus(0,0,20'haffff,0,0,1,8'h99);bus(0,1,20'haffff,8'h00,0,0,0);
  pair(20'h3ce,6,5);
  // PR1 bits 5:4 other than 00 map the memory elsewhere (19-89). The model
  // does not implement those maps: it refuses every address with an error
  // and does not call any of them unclaimed.
  pair(20'h3ce,11,8'h10);refused(20'ha0010);refused(20'hb8000);refused(20'h40000);
  bus(1,1,20'h3c2,8'h61,0,0,0);unclaimed(20'ha0010);unclaimed(20'h40000);bus(1,1,20'h3c2,8'h63,0,0,0);
  pair(20'h3ce,11,8'h00);bus(0,0,20'ha0010,0,0,1,8'h77);
  $display("PASS memory claim transactions=%0d",transactions);
  $display("PASS option registers transactions=%0d accepted=%0d",transactions,accepted);
  $finish;
 end
endmodule
