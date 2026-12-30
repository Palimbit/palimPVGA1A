// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Monitor sense and Feature Control. Input Status 0 bit 4 samples the DA15
// pin (19-8, 19-47); Feature Control is read at 3CAh and written at 3BAh or
// 3DAh as Miscellaneous Output bit 0 selects (19-46), with bits 3, 1 and 0
// read/write (19-49).
// Three controllers share the stimulus: "pin" (MONITOR_DETECT_INPUT=1, the
// bench drives monitor_detect), "builtin" (the default comparator) and
// "board" (MONITOR_DETECT_INPUT=1, fed by palim_pvga1a_monitor_detect with
// MONITOR_LOAD=000, the load of the built-in comparator). "corrected" checks
// fail on the commit before the change; "control" checks pass on both;
// "adapter" checks exist only on the current sources. BEFORE_DETECT builds
// "pin" and "board" as default controllers.
module monitor_detect_tb;
 reg clk=0;always #5 clk=~clk;reg reset_n=0;
 reg req_valid=0,req_io=1,req_write=0;reg[19:0]req_addr=0;reg[7:0]req_data=0;
 reg pin_level=0;
 integer failures=0,checks=0;
 task check(input string name,input bit ok);
  checks++;
  if(ok)$display("PASS %s",name);else begin $display("FAIL %s",name);failures++;end
  $fflush();
 endtask
 wire [2:0] ready,valid,error;wire [7:0] data[0:2];wire board_detect;
 monitor_detect_side #(.INPUT(1)) pin(.clk(clk),.reset_n(reset_n),.req_valid(req_valid),.req_io(req_io),.req_write(req_write),.req_addr(req_addr),.req_data(req_data),
  .monitor_detect(pin_level),.req_ready(ready[0]),.rsp_valid(valid[0]),.rsp_error(error[0]),.rsp_data(data[0]));
 monitor_detect_side #(.INPUT(0)) builtin(.clk(clk),.reset_n(reset_n),.req_valid(req_valid),.req_io(req_io),.req_write(req_write),.req_addr(req_addr),.req_data(req_data),
  .monitor_detect(1'b0),.req_ready(ready[1]),.rsp_valid(valid[1]),.rsp_error(error[1]),.rsp_data(data[1]));
 monitor_detect_side #(.INPUT(1)) board(.clk(clk),.reset_n(reset_n),.req_valid(req_valid),.req_io(req_io),.req_write(req_write),.req_addr(req_addr),.req_data(req_data),
  .monitor_detect(board_detect),.req_ready(ready[2]),.rsp_valid(valid[2]),.rsp_error(error[2]),.rsp_data(data[2]));
`ifdef BEFORE_DETECT
 assign board_detect=0;
`else
 palim_pvga1a_monitor_detect #(.MONITOR_LOAD(3'b000)) adapter(.clk(clk),.reset_n(reset_n),
  .io_write(req_valid && ready[2] && req_io && req_write),.io_addr(req_addr),.io_data(req_data),.monitor_detect(board_detect));
`endif
 reg [7:0] got[0:2];reg [2:0] got_error;
 task cycle(input bit w,input[19:0]a,input[7:0]d);
  integer timeout;
  timeout=0;
  @(negedge clk);req_io=1;req_write=w;req_addr=a;req_data=d;req_valid=1;
  while(ready!=3'b111)begin @(negedge clk);if(timeout++==20000)$fatal(1,"ready timeout %h",a);end
  @(negedge clk);req_valid=0;timeout=0;
  while(valid!=3'b111)begin @(negedge clk);if(timeout++==20000)$fatal(1,"response timeout %h",a);end
  for(integer n=0;n<3;n++)begin got[n]=data[n];got_error[n]=error[n];end
  @(negedge clk);
 endtask
 task dac0(input [5:0] r,g,b);cycle(1,20'h3c8,0);cycle(1,20'h3c9,{2'b0,r});cycle(1,20'h3c9,{2'b0,g});cycle(1,20'h3c9,{2'b0,b});endtask
 initial begin
  repeat(3)@(negedge clk);reset_n=1;
  cycle(1,20'h3c2,8'h67);
  // The pin decides bit 4, whatever the DAC holds.
  dac0(0,0,0);pin_level=0;cycle(0,20'h3c2,0);
  check("corrected: Input Status 0 bit 4 is the monitor sense pin (low, DAC entry 0 black)",got[0][4]==0 && !got_error[0]);
  dac0(63,63,63);pin_level=1;cycle(0,20'h3c2,0);
  check("corrected: Input Status 0 bit 4 is the monitor sense pin (high, DAC entry 0 white)",got[0][4]==1);
  // The default comparator is unchanged.
  dac0(0,0,0);cycle(0,20'h3c2,0);
  check("control: the default comparator reads 10h with DAC entry 0 black",got[1]==8'h10);
  dac0(16,0,0);cycle(0,20'h3c2,0);
  check("control: the default comparator reads 00h with DAC entry 0 red 16",got[1]==8'h00);
`ifndef BEFORE_DETECT
  for(integer v=0;v<64;v+=7)begin
   dac0(6'(v),6'(63-v),6'(v/2));cycle(0,20'h3c2,0);
   check($sformatf("adapter: the board adapter with load 000 equals the default comparator, DAC entry 0 %0d/%0d/%0d",v,63-v,v/2),got[2]==got[1]);
  end
`endif
  // Feature Control.
  cycle(1,20'h3da,8'h03);cycle(0,20'h3ca,0);
  check("control: Feature Control bits 1-0 written at 3DAh in colour mode",got[1][1:0]==2'b11 && !got_error[1]);
  cycle(1,20'h3da,8'h0b);cycle(0,20'h3ca,0);
  check("corrected: Feature Control bit 3 reads back",got[1]==8'h0b);
  cycle(1,20'h3ba,8'h00);cycle(0,20'h3ca,0);
  check("corrected: a write to 3BAh in colour mode leaves Feature Control",got[1]==8'h0b && !got_error[1]);
  cycle(1,20'h3c2,8'h66);cycle(1,20'h3ba,8'h01);cycle(0,20'h3ca,0);
  check("control: Feature Control written at 3BAh in monochrome mode",got[1][1:0]==2'b01 && !got_error[1]);
  cycle(1,20'h3da,8'h02);cycle(0,20'h3ca,0);
  check("corrected: a write to 3DAh in monochrome mode leaves Feature Control",got[1][1:0]==2'b01);
  if(failures)$fatal(1,"monitor detect: %0d of %0d checks failed",failures,checks);
  $display("PASS monitor detect and Feature Control: %0d checks",checks);$finish;
 end
 initial begin #20000000;$display("FAIL control: watchdog");$fatal(1,"watchdog");end
endmodule

// One controller with a minimal bus responder.
module monitor_detect_side #(parameter INPUT=0)(
 input wire clk,reset_n,req_valid,req_io,req_write,input wire [19:0] req_addr,input wire [7:0] req_data,input wire monitor_detect,
 output wire req_ready,rsp_valid,rsp_error,output wire [7:0] rsp_data
);
 wire rsp_unclaimed,backend_valid,backend_write,video_valid,video_reserved,configured,fault,hsync,vsync,raster_visible,pixel_ce_out,raster_border,pclk_divided,crt_irq;
 wire[15:0]backend_addr,video_addr;wire[31:0]backend_wdata;wire[3:0]backend_mask;wire[11:0]raster_x;wire[10:0]raster_y;
 wire[4:0]red,blue;wire[5:0]green;wire[1:0]vclk_select;wire [79:0] scan_config;wire ds16_n,sfdbk_n;wire video_font;
 wire bridge_idle=1'b1,backend_ready=1'b1,backend_error=1'b0,video_ready=1'b0,video_rsp=1'b0,dot_ce=1'b0;
 wire[31:0]backend_rdata=0;wire[127:0]video_data=0;
 reg backend_rsp=0;always @(posedge clk)backend_rsp<=backend_valid;
`ifdef BEFORE_DETECT
 wire unused_detect=monitor_detect;assign scan_config=0;
 palim_pvga1a_video dut(.clk,.reset_n,.bridge_idle,.req_valid,.req_io,.req_write,.req_addr,.req_data,.req_ready,.rsp_valid,.rsp_error,.rsp_data,.rsp_unclaimed,
  .backend_valid,.backend_write,.backend_ready,.backend_rsp,.backend_error,.backend_addr,.backend_wdata,.backend_mask,.backend_rdata,
  .video_valid,.video_reserved,.video_addr,.video_ready,.video_rsp,.video_data,.raster_x,.raster_y,.raster_visible,.configured,.fault,.hsync,.vsync,
  .pixel_ce_out,.raster_border,.red,.blue,.green,.dot_ce,.vclk_select,.pclk_divided,.crt_irq);
`else
 palim_pvga1a_video #(.MONITOR_DETECT_INPUT(INPUT)) dut(.*);
`endif
endmodule
