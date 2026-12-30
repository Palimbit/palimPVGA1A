// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Vertical retrace interrupt: Input Status 0 bit 7 (19-47), CRT11 bits 4 and 5
// (19-60) and the IRQ pin (19-9). The flip-flop is set at the end of the
// vertical display while CRT11 bit 4 is 1, cleared and held clear while bit 4
// is 0, and drives IRQ, active high, while bit 5 is 0. One CRTC layout that no
// engine accepts, clock select 01 (one dot per clk). With STATUS=1 the end of
// the vertical display comes from STATUS_FROM_REGISTERS and must fall
// (VRS-VDE) lines before the retrace start; with STATUS=0 and no engine the
// controller takes the end of the 400 lines of its fixed 900x449 count, 12
// lines before the retrace of that count.
// "corrected" checks fail on the commit before the interrupt; "control" checks
// pass on both. BEFORE_INTERRUPT instantiates the earlier top.
module crt_interrupt_tb #(parameter STATUS=1);
 reg clk=0;always #5 clk=~clk;reg reset_n=0;
 reg req_valid=0,req_io=1,req_write=0;reg[19:0]req_addr=0;reg[7:0]req_data=0;
 wire req_ready,rsp_valid,rsp_error,rsp_unclaimed,backend_valid,backend_write,video_valid,video_reserved,configured,fault,hsync,vsync;
 wire[7:0]rsp_data;wire[15:0]backend_addr,video_addr;wire[31:0]backend_wdata;wire[3:0]backend_mask;
 wire[11:0]raster_x;wire[10:0]raster_y;wire raster_visible,pixel_ce_out,raster_border;
 wire[4:0]red,blue;wire[5:0]green;wire[1:0]vclk_select;wire pclk_divided,crt_irq;wire dot_ce=1'b0,monitor_detect=1'b0;wire [79:0] scan_config;wire ds16_n,sfdbk_n;wire video_font;
 wire bridge_idle=1'b1,backend_ready=1'b1,video_ready=1'b0;
 reg backend_rsp=0,backend_error=0,video_rsp=0;reg[31:0]backend_rdata=0;reg[127:0]video_data=0;
`ifdef BEFORE_INTERRUPT
 assign crt_irq=0;assign scan_config=0;
 palim_pvga1a_video #(.STATUS_FROM_REGISTERS(STATUS)) dut(.*);
`else
 palim_pvga1a_video #(.STATUS_FROM_REGISTERS(STATUS)) dut(.*);
`endif
 always @(posedge clk)backend_rsp<=backend_valid;
 integer failures=0,checks=0;
 task check(input string name,input bit ok);
  checks++;
  if(ok)$display("PASS %s",name);else begin $display("FAIL %s",name);failures++;end
  $fflush();
 endtask
 reg[7:0]got_data=0;reg got_error=0;
 task cycle(input bit w,input[19:0]a,input[7:0]d);
  integer timeout;
  timeout=0;
  @(negedge clk);req_io=1;req_write=w;req_addr=a;req_data=d;req_valid=1;
  while(!req_ready)begin @(negedge clk);if(timeout++==20000)$fatal(1,"host ready timeout addr=%h",a);end
  @(negedge clk);req_valid=0;timeout=0;
  while(!rsp_valid)begin @(negedge clk);if(timeout++==20000)$fatal(1,"host response timeout addr=%h",a);end
  got_error=rsp_error;got_data=rsp_data;
  @(negedge clk);
 endtask
 task pair(input[19:0]p,input[7:0]i,d);cycle(1,p,i);cycle(1,p+1,d);endtask
 // Layout: 50 characters of 8 dots, 300 lines, 240 displayed, retrace at 260
 // for 4 lines. One line is 400 clk.
 localparam integer HT=50,HDE=40,VT=300,VDE=240,VRS=260,LINE=HT*8;
 localparam [3:0] VRE=4'h8;   // 260 = 104h, low 4; ends at 264 = 108h
 task crt11(input bit clear_n,enable_n);pair(20'h3d4,17,{2'b0,enable_n,clear_n,VRE});endtask
 longint now=0,retrace_rise=-1,irq_rise=-1,retrace_before_irq=-1,retrace_after_irq=-1;bit old_r=0,old_i=0;
 always @(posedge clk)begin
  now++;
  if(dut.retrace && !old_r)begin retrace_rise=now;if(irq_rise>0 && retrace_after_irq<0)retrace_after_irq=now;end
  if(crt_irq && !old_i && irq_rise<0)begin irq_rise=now;retrace_before_irq=retrace_rise;end
  old_r=dut.retrace;old_i=crt_irq;
 end
 task wait_retrace(input integer count);
  repeat(count)begin @(posedge dut.retrace);end
 endtask
 longint frame_start;bit irq_off=0,was_pending=0;
 initial begin
  repeat(3)@(negedge clk);reset_n=1;
  cycle(1,20'h3c2,8'h67);pair(20'h3c4,1,8'h01);
  pair(20'h3d4,17,8'h00);
  pair(20'h3d4,0,8'(HT-5));pair(20'h3d4,1,8'(HDE-1));pair(20'h3d4,6,8'(VT-2));
  pair(20'h3d4,7,{1'b0,1'b0,1'b0,2'b0,1'(VRS>>8),1'((VDE-1)>>8),1'((VT-2)>>8)});
  pair(20'h3d4,18,8'(VDE-1));pair(20'h3d4,16,8'(VRS));pair(20'h3d4,23,8'ha3);
  crt11(0,0);
  // Held clear: two frames with bit 4 = 0.
  wait_retrace(2);repeat(LINE*20)@(negedge clk);
  cycle(0,20'h3c2,0);
  check("control: CRT11 bit 4 = 0 holds Input Status 0 bit 7 at 0",!got_error && got_data[7]==0);
  check("control: Input Status 0 bits 6-0 unchanged (monitor sense 10h, reserved 0)",got_data[6:0]==7'h10);
  check("control: IRQ inactive while held clear",crt_irq==0);
  // Arm: bit 4 = 1, interrupt enabled (bit 5 = 0).
  crt11(1,0);irq_rise=-1;retrace_after_irq=-1;
  // Two retrace starts, so that one whole frame passes after arming.
  wait_retrace(2);@(negedge clk);
  cycle(0,20'h3c2,0);
  check("corrected: the end of the vertical display sets Input Status 0 bit 7",!got_error && got_data[7]==1);
  check("corrected: IRQ follows the pending interrupt when CRT11 bit 5 = 0",crt_irq==1 && irq_rise>0);
  if(STATUS)check("corrected: the interrupt is set at the end of the vertical display",
                  irq_rise>0 && retrace_after_irq-irq_rise==longint'(VRS-VDE)*LINE);
  // One clk after the end of line 399.
  else check("corrected: the interrupt is set at the end of the display of the fixed count",irq_rise>0 && retrace_after_irq-irq_rise==12*900-1);
  // Latched across frames.
  wait_retrace(2);cycle(0,20'h3c2,0);
  check("corrected: the interrupt stays pending across frames",got_data[7]==1);
  // Disable: bit 5 = 1 hides IRQ but not the status bit.
  crt11(1,1);@(negedge clk);irq_off=crt_irq;
  cycle(0,20'h3c2,0);
  check("corrected: CRT11 bit 5 = 1 disables IRQ while the status bit stays pending",irq_off==0 && got_data[7]==1);
  // Clear a pending interrupt.
  was_pending=got_data[7];
  crt11(0,0);cycle(0,20'h3c2,0);
  check("corrected: CRT11 bit 4 = 0 clears a pending interrupt",was_pending && got_data[7]==0 && crt_irq==0);
  wait_retrace(1);@(negedge clk);cycle(0,20'h3c2,0);
  check("control: the interrupt stays clear while bit 4 is 0",got_data[7]==0 && crt_irq==0);
  if(failures)$fatal(1,"CRT interrupt: %0d of %0d checks failed",failures,checks);
  $display("PASS CRT interrupt: %0d checks",checks);$finish;
 end
 initial begin #200000000;$display("FAIL control: watchdog");$fatal(1,"interrupt watchdog");end
endmodule
