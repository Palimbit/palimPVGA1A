// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// COMPACT_HOST=1 against COMPACT_HOST=0, both with the same requests and the
// same memory answers. Every output is compared on every clock, and so are the
// state of the configuration sequencer, its stability count and the two
// "format changed" conditions. The requests are random reads and writes of
// every VGA port and index, of the DAC and of the video memory, with writes
// that change one bit of the value read just before, in runs
// separated by pauses; a text mode is programmed from time to time and left
// alone until the display engine runs, and the requests then go on over it.
// In every round one more format write is timed to arrive within a few clocks
// of the start of the engine. A format write undone within the two pixels in
// which the engine is loaded is not made: COMPACT_HOST=1 restarts the engine
// for it and COMPACT_HOST=0 does not.
// Resets are applied at random moments; no request is made in the 130 clocks
// after one, in which COMPACT_HOST=1 takes none.
module compact_host_tb #(parameter EXTERNAL=1,parameter STATUS=1);
 reg clk=0;always #5 clk=~clk;reg reset_n=0;
 reg req_valid=0,req_io=1,req_write=0;reg[19:0]req_addr=0;reg[7:0]req_data=0;
 wire req_ready,rsp_valid,rsp_error,rsp_unclaimed,backend_valid,backend_write,video_valid,video_reserved,configured,fault,hsync,vsync;
 wire[7:0]rsp_data;wire[15:0]backend_addr,video_addr;wire[31:0]backend_wdata;wire[3:0]backend_mask;
 wire[11:0]raster_x;wire[10:0]raster_y;wire raster_visible,pixel_ce_out,raster_border;
 wire[4:0]red,blue;wire[5:0]green;wire[1:0]vclk_select;wire pclk_divided,crt_irq;wire monitor_detect=1'b0;wire [79:0] scan_config;wire ds16_n,sfdbk_n;
 wire dot_ce;
 reg busy=0,saved_cpu=0,saved_write=0;reg[15:0]saved_addr=0;reg[31:0]saved_data=0;reg[3:0]saved_mask=0;integer delay_cycles=0;
 reg backend_rsp=0,backend_error=0,video_rsp=0;reg[31:0]backend_rdata=0;reg[127:0]video_data=0;
 reg[31:0]ram[0:65535];
 wire bridge_idle=!busy,backend_ready=!busy && !video_valid && !video_reserved,video_ready=!busy;
 palim_pvga1a_video_tick dot_source(.clk(clk),.reset_n(reset_n),.clock_select(vclk_select),.divided(1'b0),.pixel_ce(dot_ce));
 localparam W=1+1+1+8+1+1+1+16+32+4+1+1+16+12+11+1+1+1+1+1+1+1+5+5+6+2+1+1+2+80;
 wire [W-1:0] lock_ref={req_ready,rsp_valid,rsp_error,rsp_data,rsp_unclaimed,backend_valid,backend_write,backend_addr,backend_wdata,backend_mask,
  video_valid,video_reserved,video_addr,raster_x,raster_y,raster_visible,configured,fault,hsync,vsync,pixel_ce_out,raster_border,red,blue,green,
  vclk_select,pclk_divided,crt_irq,ds16_n,sfdbk_n,scan_config};
 wire [W-1:0] lock_dut;
 palim_pvga1a_video #(.EXTERNAL_DOT_ENABLE(EXTERNAL),.STATUS_FROM_REGISTERS(STATUS),.SHARED_RASTER(1),.SPLIT_ROW_CACHE(1),.WINDOW_RAM_DELAY(1),
  .LOCKED_PR_READABLE(0)) reference(.*);
 palim_pvga1a_video #(.EXTERNAL_DOT_ENABLE(EXTERNAL),.STATUS_FROM_REGISTERS(STATUS),.SHARED_RASTER(1),.SPLIT_ROW_CACHE(1),.WINDOW_RAM_DELAY(1),
  .LOCKED_PR_READABLE(0),.COMPACT_HOST(1)) dut(.clk(clk),.reset_n(reset_n),.bridge_idle(bridge_idle),.dot_ce(dot_ce),.monitor_detect(monitor_detect),
  .req_valid(req_valid),.req_io(req_io),.req_write(req_write),.req_addr(req_addr),.req_data(req_data),
  .backend_ready(backend_ready),.backend_rsp(backend_rsp),.backend_error(backend_error),.backend_rdata(backend_rdata),
  .video_ready(video_ready),.video_rsp(video_rsp),.video_data(video_data),
  .req_ready(lock_dut[W-1]),.rsp_valid(lock_dut[W-2]),.rsp_error(lock_dut[W-3]),.rsp_data(lock_dut[W-4-:8]),.rsp_unclaimed(lock_dut[W-12]),
  .backend_valid(lock_dut[W-13]),.backend_write(lock_dut[W-14]),.backend_addr(lock_dut[W-15-:16]),.backend_wdata(lock_dut[W-31-:32]),
  .backend_mask(lock_dut[W-63-:4]),.video_valid(lock_dut[W-67]),.video_reserved(lock_dut[W-68]),.video_addr(lock_dut[W-69-:16]),
  .raster_x(lock_dut[W-85-:12]),.raster_y(lock_dut[W-97-:11]),.raster_visible(lock_dut[W-108]),.configured(lock_dut[W-109]),
  .fault(lock_dut[W-110]),.hsync(lock_dut[W-111]),.vsync(lock_dut[W-112]),.pixel_ce_out(lock_dut[W-113]),.raster_border(lock_dut[W-114]),
  .red(lock_dut[W-115-:5]),.blue(lock_dut[W-120-:5]),.green(lock_dut[W-125-:6]),.vclk_select(lock_dut[W-131-:2]),
  .pclk_divided(lock_dut[W-133]),.crt_irq(lock_dut[W-134]),.ds16_n(lock_dut[W-135]),.sfdbk_n(lock_dut[W-136]),.scan_config(lock_dut[79:0]));
 // Memory: one access at a time, answered after a few clocks.
 always @(posedge clk)begin
  backend_rsp<=0;video_rsp<=0;backend_error<=0;
  if(!reset_n)busy<=0;
  else if(!busy)begin
   if(video_valid && video_ready)begin busy<=1;saved_cpu<=0;saved_addr<=video_addr;delay_cycles<=3;end
   else if(backend_valid && backend_ready)begin
    busy<=1;saved_cpu<=1;saved_addr<=backend_addr;saved_write<=backend_write;saved_data<=backend_wdata;saved_mask<=backend_mask;delay_cycles<=$urandom_range(0,3);
   end
  end else if(delay_cycles!=0)delay_cycles<=delay_cycles-1;
  else begin
   busy<=0;
   if(saved_cpu)begin
    backend_rsp<=1;backend_error<=($urandom_range(0,199)==0);backend_rdata<=ram[saved_addr];
    if(saved_write)for(integer n=0;n<4;n++)if(saved_mask[n])ram[saved_addr][n*8+:8]<=saved_data[n*8+:8];
   end else begin video_rsp<=1;for(integer n=0;n<4;n++)video_data[n*32+:32]<=ram[16'(saved_addr+n)];end
  end
 end
 // req_ready is compared while a request waits for it.
 wire [W-1:0] ready_unused={!req_valid,{(W-1){1'b0}}};
 longint cycles=0,run_cycles=0;integer transactions=0,reads=0,errors=0,format_changes=0,drains=0,resets=0,starts=0;
 reg [2:0] old_state=0;
 always @(posedge clk)begin
  cycles++;
  if((lock_dut|ready_unused)!==(lock_ref|ready_unused))$fatal(1,"output mismatch at cycle %0d: differing bits %h (addr %h write %b)",cycles,lock_dut^lock_ref,req_addr,req_write);
  if(reset_n)begin
   if(dut.state!==reference.state || dut.stable!==reference.stable)$fatal(1,"sequencer mismatch at cycle %0d",cycles);
   if(dut.config_moved!==reference.config_moved)$fatal(1,"format change mismatch at cycle %0d (addr %h)",cycles,req_addr);
   if((reference.state==3 || reference.state==4) && dut.signature_moved!==reference.signature_moved)$fatal(1,"start format mismatch at cycle %0d",cycles);
   if(reference.config_moved)format_changes++;
   if(reference.state==4)run_cycles++;
   if(reference.state==5 && old_state!=5)drains++;
   if(reference.state==4 && old_state!=4)starts++;
   old_state<=reference.state;
  end
 end
 // No request in the 130 clocks after a reset: COMPACT_HOST=1 takes none in 128.
 reg after_reset=0;reg [7:0] last_data=0;integer flips=0;
 task bus(input bit io,w,input[19:0]a,input[7:0]d);
  integer timeout_count,seen;
  timeout_count=0;
  if(!reset_n || after_reset)begin wait(reset_n);repeat(130)@(negedge clk);after_reset=0;end
  @(negedge clk);req_io=io;req_write=w;req_addr=a;req_data=d;req_valid=1;
  seen=resets;
  while(!req_ready && resets==seen)begin @(negedge clk);timeout_count++;if(timeout_count==200000)$fatal(1,"ready timeout addr=%h",a);end
  @(negedge clk);req_valid=0;
  timeout_count=0;
  while(!rsp_valid && resets==seen)begin @(negedge clk);timeout_count++;if(timeout_count==200000)$fatal(1,"response timeout addr=%h",a);end
  transactions++;if(!w)reads++;last_data=rsp_data;if(rsp_error)errors++;
  repeat($urandom_range(0,7)==0?$urandom_range(1,6):0)@(negedge clk);
 endtask
 task pair(input[19:0]p,input[7:0]i,d);bus(1,1,p,i);bus(1,1,p+1,d);endtask
 task ac(input[7:0]i,d);bus(1,1,20'h3c0,i);bus(1,1,20'h3c0,d);endtask
 function [7:0] crt(input integer n);
  case(n)0:crt=8'h5f;1:crt=8'h4f;2:crt=8'h50;3:crt=8'h02;4:crt=8'h54;5:crt=8'h80;6:crt=8'hbf;7:crt=8'h1f;9:crt=8'h4f;
   10:crt=8'h20;11:crt=8'h0f;16:crt=8'h9c;17:crt=8'h0e;18:crt=8'h8f;19:crt=8'h28;20:crt=8'h0e;
   21:crt=8'h96;22:crt=8'hb9;23:crt=8'ha3;24:crt=8'hff;default:crt=0;endcase
 endfunction
 // An 80 column text mode, 8 dots wide.
 task program_text;
  bus(1,0,20'h3da,0);bus(1,1,20'h3c0,0);bus(1,1,20'h3c2,8'h63);
  pair(20'h3ce,15,5);pair(20'h3ce,14,0);pair(20'h3ce,12,1);pair(20'h3ce,13,0);pair(20'h3ce,9,0);pair(20'h3ce,10,0);pair(20'h3ce,11,0);
  pair(20'h3c4,1,1);pair(20'h3c4,3,0);pair(20'h3c4,2,3);pair(20'h3c4,4,2);pair(20'h3ce,5,16);pair(20'h3ce,6,14);pair(20'h3ce,8,255);
  pair(20'h3d4,17,14);
  for(integer n=0;n<25;n++)pair(20'h3d4,8'(n),crt(n));
  bus(1,0,20'h3da,0);
  for(integer n=0;n<16;n++)ac(8'(n),8'(n));
  ac(16,8);ac(17,33);ac(18,15);ac(19,0);ac(20,0);bus(1,1,20'h3c0,32);
  bus(1,1,20'h3c6,255);
 endtask
 // One random request. gentle: only writes that leave the display format alone
 // are likely, so that the running engine is kept for a while.
 task random_request(input bit gentle);
  integer kind;reg [7:0] index,data;reg [19:0] port;
  kind=$urandom_range(0,99);data=$urandom;
  if($urandom_range(0,3)==0)data=8'(1<<$urandom_range(0,7));
  if(kind<28)begin // CRTC
   port=($urandom_range(0,15)==0)?20'h3b4:20'h3d4;
   index=gentle?8'($urandom_range(10,15)):($urandom_range(0,9)==0?8'($urandom):8'($urandom_range(0,26)));
   if($urandom_range(0,5)!=0)bus(1,1,port,index);
   if($urandom_range(0,7)==0)bus(1,0,port,0);
   if($urandom_range(0,3)==0)begin bus(1,0,port+1,0);bus(1,1,port+1,last_data^8'(1<<$urandom_range(0,7)));flips++;end
   else bus(1,8'($urandom_range(0,gentle?1:2)!=0),port+1,data);
   if($urandom_range(0,1)==0)bus(1,0,port+1,0);
  end else if(kind<40)begin // sequencer
   index=gentle?8'd2:($urandom_range(0,9)==0?8'($urandom):8'($urandom_range(0,5)));
   if($urandom_range(0,5)!=0)bus(1,1,20'h3c4,index);
   if($urandom_range(0,7)==0)bus(1,0,20'h3c4,0);
   if($urandom_range(0,3)==0)begin bus(1,0,20'h3c5,0);bus(1,1,20'h3c5,last_data^8'(1<<$urandom_range(0,7)));flips++;end
   else bus(1,8'($urandom_range(0,2)!=0),20'h3c5,data);
   if($urandom_range(0,1)==0)bus(1,0,20'h3c5,0);
  end else if(kind<58)begin // graphics and extensions
   index=gentle?8'($urandom_range(0,4)):($urandom_range(0,9)==0?8'($urandom):8'($urandom_range(0,15)));
   if($urandom_range(0,5)!=0)bus(1,1,20'h3ce,index);
   if($urandom_range(0,7)==0)bus(1,0,20'h3ce,0);
   if(index[3:0]==15 && $urandom_range(0,3)!=0)data=5;
   if($urandom_range(0,3)==0 && index[3:0]!=15)begin bus(1,0,20'h3cf,0);bus(1,1,20'h3cf,last_data^8'(1<<$urandom_range(0,7)));flips++;end
   else bus(1,8'($urandom_range(0,2)!=0),20'h3cf,data);
   if($urandom_range(0,1)==0)bus(1,0,20'h3cf,0);
  end else if(kind<72)begin // attribute controller
   if($urandom_range(0,3)!=0)bus(1,0,$urandom_range(0,7)==0?20'h3ba:20'h3da,0);
   index=gentle?8'h31:($urandom_range(0,9)==0?8'($urandom):{2'b0,1'($urandom),5'($urandom_range(0,21))});
   bus(1,1,20'h3c0,index);
   if($urandom_range(0,3)==0)bus(1,0,20'h3c1,0);
   if($urandom_range(0,5)!=0)bus(1,1,($urandom_range(0,9)==0)?20'h3c1:20'h3c0,data);
   if($urandom_range(0,1)==0)bus(1,0,20'h3c1,0);
   if($urandom_range(0,3)==0)bus(1,1,20'h3c0,8'h20);
  end else if(kind<82)begin // DAC
   port=20'h3c6+20'($urandom_range(0,3));
   bus(1,1'($urandom),port,data);
   repeat($urandom_range(0,7))bus(1,1'($urandom_range(0,5)!=0),20'h3c9,data+8'($urandom));
   if($urandom_range(0,2)==0)begin bus(1,1,20'h3c7,data);repeat($urandom_range(0,7))bus(1,0,20'h3c9,0);end
  end else if(kind<90)begin // memory
   port=gentle?20'ha0000+20'($urandom_range(0,20'h1ffff)):20'h90000+20'($urandom_range(0,20'h3ffff));
   bus(0,1'($urandom),port,data);
  end else if(kind<94 && !gentle)begin // Miscellaneous Output
   bus(1,0,20'h3cc,0);
   bus(1,1,20'h3c2,$urandom_range(0,3)==0?data:(last_data^8'(1<<$urandom_range(0,7))));
   bus(1,0,20'h3cc,0);
  end else begin // status and every other port
   port=$urandom_range(0,2)==0?20'h3b0+20'($urandom_range(0,47)):($urandom_range(0,1)?20'h3c2:$urandom_range(0,1)?20'h3ca:20'h3da);
   bus(1,gentle?1'b0:1'($urandom_range(0,3)==0),port,data);
  end
 endtask
 integer seed,rounds,race,races=0;
 initial begin
  if(!$value$plusargs("seed=%d",seed))seed=1;
  if(!$value$plusargs("rounds=%d",rounds))rounds=6;
  race=seed;void'($urandom(race));
  for(integer n=0;n<65536;n++)ram[n]={$urandom};
  repeat(5)@(negedge clk);reset_n=1;after_reset=1;
  for(integer round=0;round<rounds;round++)begin
   repeat($urandom_range(1500,4000))random_request(0);
   // A reset in the middle of a request or between two.
   if($urandom_range(0,2)==0)begin
    fork begin repeat($urandom_range(0,20))@(negedge clk);reset_n=0;after_reset=1;resets++;repeat($urandom_range(1,4))@(negedge clk);reset_n=1;end join_none
    repeat($urandom_range(20,90))random_request(0);
   end
   program_text();
   // A format write timed around the clock in which the engine is started:
   // taken two clocks before it, one before (its change arrives in the very
   // clock of the start), in it, or once the engine is being loaded.
   race=(round+seed)%4;
   if(race==3)wait(reference.state==1);else wait(reference.stable==16'(65533+race));
   bus(1,1,20'h3c2,8'h67);races++;
   repeat(66000)@(negedge clk);
   for(integer n=0;n<4000 && !configured;n++)repeat(100)@(negedge clk);
   repeat($urandom_range(100,400))random_request(1);
   repeat($urandom_range(0,3000))@(negedge clk);
  end
  if(starts==0 || drains==0 || format_changes<100)$fatal(1,"weak run: starts=%0d drains=%0d changes=%0d",starts,drains,format_changes);
  $display("PASS compact host seed=%0d cycles=%0d transactions=%0d reads=%0d errors=%0d format_changes=%0d starts=%0d drains=%0d run_cycles=%0d resets=%0d races=%0d flips=%0d",
   seed,cycles,transactions,reads,errors,format_changes,starts,drains,run_cycles,resets,races,flips);
  $finish;
 end
endmodule
