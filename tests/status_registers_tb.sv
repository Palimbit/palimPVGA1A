// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Input Status 1 (19-48) from the CRTC registers, on layouts that no display
// engine accepts. Only the timing registers, the dot clock and the character
// width are programmed; the engines stay unconfigured. The expected timing is
// computed from the register descriptions (19-56 to 19-63, 19-47, 19-51,
// 19-90) and compared with the status signals the controller gives 3DAh:
// line period, display-enable run, enabled runs per frame, frame period,
// vertical retrace width and its position in the frame.
// The clock select is 01 (one dot per clk with the default tick) and, with
// EXTERNAL_DOT_ENABLE, dot_ce is high on every clk, so a dot is one clk, or two
// with the divided clock.
// "corrected" checks fail on the commit before STATUS_FROM_REGISTERS; "control"
// checks pass on both (one layout is the 720x400 timing that the fixed count of
// that commit already gave). BEFORE_STATUS instantiates the earlier top.
module status_registers_tb #(parameter EXTERNAL=0);
 reg clk=0;always #5 clk=~clk;reg reset_n=0;
 reg req_valid=0,req_io=1,req_write=0;reg[19:0]req_addr=0;reg[7:0]req_data=0;
 wire req_ready,rsp_valid,rsp_error,rsp_unclaimed,backend_valid,backend_write,video_valid,video_reserved,configured,fault,hsync,vsync;
 wire[7:0]rsp_data;wire[15:0]backend_addr,video_addr;wire[31:0]backend_wdata;wire[3:0]backend_mask;
 wire[11:0]raster_x;wire[10:0]raster_y;wire raster_visible,pixel_ce_out,raster_border;
 wire[4:0]red,blue;wire[5:0]green;wire[1:0]vclk_select;wire pclk_divided,crt_irq;wire dot_ce=1'b1,monitor_detect=1'b0;wire [79:0] scan_config;wire ds16_n,sfdbk_n;wire video_font;
 wire bridge_idle=1'b1,backend_ready=1'b1,video_ready=1'b0;
 reg backend_rsp=0,backend_error=0,video_rsp=0;reg[31:0]backend_rdata=0;reg[127:0]video_data=0;
`ifdef BEFORE_STATUS
 assign crt_irq=0;assign scan_config=0;
 palim_pvga1a_video #(.EXTERNAL_DOT_ENABLE(EXTERNAL)) dut(.*);
`else
 palim_pvga1a_video #(.EXTERNAL_DOT_ENABLE(EXTERNAL),.STATUS_FROM_REGISTERS(1)) dut(.*);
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
 // Measurement of the signals that 3DAh reads: bit 0 is !active, bit 3 retrace.
 longint now=0,rise[0:3],fall_after,active_first,run_start,run_length,runs;integer rises=0;bit measuring=0,old_r=0,old_a=0,run_bad=0;
 always @(posedge clk)begin
  now++;
  if(measuring)begin
   if(dut.retrace && !old_r)begin if(rises<4)rise[rises]=now;rises++;end
   if(!dut.retrace && old_r && rises==1)fall_after=now;
   if(dut.active && !old_a)run_start=now;
   if(!dut.active && old_a && rises==1)begin
    runs++;if(active_first<0)active_first=run_start;
    if(run_length<0)run_length=now-run_start;else if(now-run_start!=run_length)run_bad=1;
   end
  end
  old_r=dut.retrace;old_a=dut.active;
 end
 // One layout: total chars, displayed chars, total/displayed/retrace-start
 // lines, CRT11[3:0], Clocking Mode, PR2 bits 4:3 and CRT17.
 task layout(input string kind,input string name,input integer ht,hde,vt,vde,vrs,input [3:0] vre,input [7:0] seq01,input [1:0] pr2cc,input [7:0] crt17);
  integer dots,dot,line,vstep,width,expected_runs;longint frame,deadline;
  begin
   pair(20'h3c4,1,seq01);
   pair(20'h3ce,15,5);pair(20'h3ce,12,{3'b0,pr2cc,3'b0});
   pair(20'h3d4,17,8'h00);   // CRT11 bit 7 clear: CRT00-07 writable
   pair(20'h3d4,0,8'(ht-5));pair(20'h3d4,1,8'(hde-1));
   pair(20'h3d4,6,8'(vt-2));pair(20'h3d4,7,{1'(vrs>>9),1'((vde-1)>>9),1'((vt-2)>>9),2'b0,1'(vrs>>8),1'((vde-1)>>8),1'((vt-2)>>8)});
   pair(20'h3d4,18,8'(vde-1));pair(20'h3d4,16,8'(vrs));pair(20'h3d4,17,{4'b0,vre});pair(20'h3d4,23,crt17);
   dots=pr2cc==0?(seq01[0]?8:9):pr2cc==1?7:pr2cc==2?9:10;dot=seq01[3]?2:1;
   line=ht*dots*dot;vstep=crt17[2]?2:1;frame=longint'(vt)*vstep*line;
   // Retrace ends at the first later line whose count matches CRT11[3:0]; the
   // line count restarts at the vertical total on the way.
   width=0;for(integer n=vrs;width==0 || (n&15)!=vre;n=(n+1)%vt)width++;
   expected_runs=(vde<vt?vde:vt)*vstep;
   rises=0;run_length=-1;run_bad=0;runs=0;active_first=-1;fall_after=-1;
   repeat(3*line)@(negedge clk);measuring=1;deadline=now+5*frame+10*line;
   while(rises<3 && now<deadline)@(negedge clk);
   measuring=0;
   check({"control: ",name," engines leave the layout unconfigured"},!configured);
   check({kind,": ",name," frame period from the vertical total"},rises>=3 && rise[2]-rise[1]==frame && rise[1]-rise[0]==frame);
   check({kind,": ",name," vertical retrace width from CRT11[3:0]"},rises>=3 && fall_after-rise[0]==longint'(width)*vstep*line);
   check({kind,": ",name," display-enable run from CRT01"},!run_bad && run_length==longint'(hde<ht?hde:ht)*dots*dot);
   check({kind,": ",name," enabled lines per frame from the vertical display end"},rises>=3 && runs==expected_runs);
   // The first enabled line after the retrace start: that line itself when it
   // is displayed, else the first line of the next frame.
   check({kind,": ",name," retrace start in the frame"},rises>=3 && active_first-rise[0]==(vrs<vde?0:longint'(vt-vrs)*vstep*line));
  end
 endtask
 initial begin
  repeat(3)@(negedge clk);reset_n=1;
  cycle(1,20'h3c2,8'h67);           // colour, clock select 01
  layout("corrected","640x480 lines, 8-dot",100,80,525,480,490,4'hc,8'h01,0,8'ha3);
  // The 720x400 timing at 9-dot divided is also what the fixed count of the
  // earlier commit gives, so it is a control there.
  layout("control","40 columns, 9-dot divided (the fixed 900x449 count)",50,40,449,400,412,4'he,8'h08,0,8'ha3);
  layout("corrected","40 columns, 8-dot divided, 350 lines",50,40,449,350,412,4'he,8'h09,0,8'ha3);
  layout("corrected","half line rate (CRT17 bit 2)",40,32,150,120,130,4'h5,8'h01,0,8'ha7);
  layout("corrected","10-dot characters (PR2 bits 4:3)",60,50,200,180,190,4'h4,8'h00,3,8'ha3);
  layout("corrected","7-dot characters, short frame",30,24,40,40,36,4'h9,8'h00,1,8'ha3);
  // Input Status 1 through the host: reserved bits and agreement with the counter.
  cycle(0,20'h3da,0);
  check("control: 3DAh reserved bits read 0",got_data[7:6]==0 && got_data[2:1]==0 && !got_error);
  if(failures)$fatal(1,"Input Status 1: %0d of %0d checks failed",failures,checks);
  $display("PASS Input Status 1 from the CRTC registers: %0d checks",checks);$finish;
 end
 initial begin #400000000;$display("FAIL control: watchdog");$fatal(1,"status watchdog");end
endmodule
