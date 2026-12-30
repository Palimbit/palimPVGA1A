// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Attribute Mode Control bit 1, Mono/Color Emulation (PVGA1A 19-73/74:
// 0 = colour display attributes, 1 = MDA attributes), in 80x25 text with
// nine-dot characters at the monochrome I/O addresses (Miscellaneous Output
// A6h, CRTC at 3B4h/3B5h, B0000h odd/even window). The register values are
// those of the 720x400 monochrome text mode; the cursor is switched off
// (CRT0A bit 5) and no attribute has bit 7 set, so that no blink phase
// differs between the frames that are compared.
// Each check prints PASS or FAIL with its name, and the run fails at the end
// if any failed:
//   mono:    AC10h = 0Eh (MDA attributes) configures the raster and gives
//            the same frame as AC10h = 0Ch, since the character and
//            attribute bytes have one format in both settings (IBM VGA 2-16)
//            and the underline scan is set by CRT14 in both (IBM VGA 2-72).
//   control: AC10h reads back as written, and AC10h = 0Ch (colour
//            attributes) configures the raster and shows text.
// The video memory is a model owned by the bench and filled directly:
// characters in plane 0, attributes in plane 1 and glyph rows in plane 2.
// Authored values only; no ROM or font of any manufacturer.
module mode7_mono_emulation_tb;
 reg clk=0;always #17.777778 clk=~clk;reg reset_n=0;
 reg req_valid=0,req_io=1,req_write=0;reg[19:0]req_addr=0;reg[7:0]req_data=0;
 wire req_ready,rsp_valid,rsp_error,rsp_unclaimed,backend_valid,backend_write,video_valid,video_reserved,configured,fault,hsync,vsync;
 wire[7:0]rsp_data;wire[15:0]backend_addr,video_addr;wire[31:0]backend_wdata;wire[3:0]backend_mask;
 wire[4:0]red,blue;wire[5:0]green;wire[11:0]raster_x;wire[10:0]raster_y;wire raster_visible,pixel_ce_out,raster_border,crt_irq,pclk_divided;
 wire[1:0]vclk_select;wire[79:0]scan_config;wire ds16_n,sfdbk_n;
 reg backend_rsp=0,video_rsp=0;reg[31:0]backend_rdata=0;reg[127:0]video_data=0;
 wire bridge_idle=1'b1,dot_ce=1'b0,monitor_detect=1'b0,backend_ready=1'b1,backend_error=1'b0,video_ready=1'b1;
 wire video_font;
 palim_pvga1a_video dut(.*);
 // One-clock memory model: a write is stored, a read and a display quad are
 // answered on the next clock.
 reg[31:0]ram[0:65535];
 always @(posedge clk)begin
  backend_rsp<=backend_valid;video_rsp<=video_valid;
  if(backend_valid)begin
   backend_rdata<=ram[backend_addr];
   if(backend_write)for(integer n=0;n<4;n++)if(backend_mask[n])ram[backend_addr][n*8+:8]<=backend_wdata[n*8+:8];
  end
  if(video_valid)for(integer n=0;n<4;n++)video_data[n*32+:32]<=ram[16'(video_addr+16'(n))];
 end
 integer failed=0,passed=0;
 task result(input bit ok,input string name);
  if(ok)passed++;else failed++;
  $display("%0s %0s",ok?"PASS":"FAIL",name);$fflush();
 endtask
 task bus(input bit w,input[19:0]a,input[7:0]d,output[7:0]q);
  integer t;
  t=0;@(negedge clk);req_io=1;req_write=w;req_addr=a;req_data=d;req_valid=1;
  while(!req_ready)begin @(negedge clk);t++;if(t==20000)$fatal(1,"host ready timeout %h",a);end
  @(negedge clk);req_valid=0;t=0;
  while(!rsp_valid)begin @(negedge clk);t++;if(t==20000)$fatal(1,"host response timeout %h",a);end
  q=rsp_data;
  if(rsp_error || rsp_unclaimed)$fatal(1,"io %h error=%b unclaimed=%b",a,rsp_error,rsp_unclaimed);
  @(negedge clk);
 endtask
 reg[7:0]q;
 task out(input[15:0]p,input[7:0]d);bus(1,{4'd0,p},d,q);endtask
 task pair(input[15:0]p,input[7:0]i,d);out(p,i);out(p+1,d);endtask
 // Attribute register write: reset the flip-flop (read 3BAh), index, data.
 // The palette (indexes 0-15) is written with PAS=0; the other registers
 // with PAS=1, which keeps the display on.
 task ac(input[7:0]i,d);bus(0,20'h3ba,0,q);out(16'h3c0,i<16?i:i|8'h20);out(16'h3c0,d);endtask
 function[7:0]crt(input integer i);
  case(i)
   0:crt='h5f;1:crt='h4f;2:crt='h50;3:crt='h82;4:crt='h55;5:crt='h81;6:crt='hbf;7:crt='h1f;
   9:crt='h4d;10:crt='h2b;11:crt='h0c;16:crt='h9c;17:crt='h8e;18:crt='h8f;19:crt='h28;20:crt='h0d;
   21:crt='h96;22:crt='hb9;23:crt='ha3;24:crt='hff;default:crt=0;
  endcase
 endfunction
 // Attributes of the monochrome set, bit 7 clear: 07h normal, 0Fh intense,
 // 01h underline, 09h intense underline, 70h reverse, 00h hidden.
 function[7:0]attribute(input integer n);
  case(n%6)0:attribute='h07;1:attribute='h0f;2:attribute='h01;3:attribute='h09;4:attribute='h70;default:attribute='h00;endcase
 endfunction
 task set_mode(input[7:0]ac10);
  out(16'h3c4,0);out(16'h3c5,1);
  pair(16'h3c4,1,8'h00);pair(16'h3c4,2,8'h03);pair(16'h3c4,3,8'h00);pair(16'h3c4,4,8'h02);
  out(16'h3c2,8'ha6);pair(16'h3c4,0,8'h03);
  pair(16'h3b4,8'h11,8'h0e);
  for(integer i=0;i<25;i++)pair(16'h3b4,8'(i),crt(i));
  for(integer i=0;i<16;i++)ac(8'(i),i==0?8'h00:i<8?8'h08:i==8?8'h10:8'h18);
  ac(8'h10,ac10);ac(8'h11,8'h00);ac(8'h12,8'h0f);ac(8'h13,8'h08);ac(8'h14,8'h00);
  pair(16'h3ce,0,0);pair(16'h3ce,1,0);pair(16'h3ce,2,0);pair(16'h3ce,3,0);pair(16'h3ce,4,0);
  pair(16'h3ce,5,8'h10);pair(16'h3ce,6,8'h0a);pair(16'h3ce,7,0);pair(16'h3ce,8,8'hff);
  out(16'h3c6,8'hff);out(16'h3c8,0);
  // DAC: entry 0 black, 08h green, 10h light grey, 18h white (six bits).
  for(integer e=0;e<32;e++)begin
   out(16'h3c9,0);out(16'h3c9,e==8?8'h2a:e==16?8'h2a:e==24?8'h3f:0);out(16'h3c9,0);
  end
 endtask
 // Wait for the raster to be configured, at most limit_ms milliseconds.
 task wait_configured(input integer limit_ms,output bit ok);
  integer cycles;
  cycles=0;ok=0;
  while(cycles<limit_ms*28125 && !ok)begin @(negedge clk);cycles++;ok=configured && !fault;end
 endtask
 // A frame starts where raster_y wraps to a lower value. One process both
 // finds the frame edges and sums the visible pixels between two of them, so
 // the result does not depend on the order in which processes wake up.
 integer last_y=0,lit_count=0;reg[1:0]capture=0;reg[63:0]frame_sum=0;
 always @(negedge clk)if(pixel_ce_out)begin
  if(int'(raster_y)<last_y)begin
   if(capture==1)begin capture=2;frame_sum=64'h9e3779b97f4a7c15;lit_count=0;end
   else if(capture==2)capture=3;
  end
  last_y=raster_y;
  if(capture==2 && raster_visible)begin
   frame_sum=(frame_sum*64'd1099511628211)^{raster_x,raster_y,red,green,blue};
   if(red!=0 || green!=0 || blue!=0)lit_count++;
  end
 end
 task frame(output[63:0]sum,output integer lit);
  capture=1;wait(capture==3);sum=frame_sum;lit=lit_count;capture=0;
 endtask
 reg ok;reg[63:0]mono_sum,colour_sum;integer mono_lit,colour_lit;
 initial begin
  for(integer a=0;a<65536;a++)
   ram[a]={8'h00,8'((a*29)^(a>>5)),attribute(a),8'(a)};
  repeat(8)@(negedge clk);reset_n=1;repeat(8)@(negedge clk);
  set_mode(8'h0e);
  wait_configured(40,ok);
  result(ok,"mono: AC10h=0Eh text configures within 40 ms");
  bus(0,20'h3ba,0,q);out(16'h3c0,8'h30);bus(0,20'h3c1,0,q);
  result(q==8'h0e,"control: AC10h reads back 0Eh");
  mono_sum=0;mono_lit=0;colour_sum=1;colour_lit=0;
  if(ok)frame(mono_sum,mono_lit);
  ac(8'h10,8'h0c);
  wait_configured(40,ok);
  result(ok,"control: AC10h=0Ch text configures within 40 ms");
  if(ok)frame(colour_sum,colour_lit);
  result(colour_lit>1000,"control: the colour-emulation frame shows text");
  result(mono_sum==colour_sum && mono_lit==colour_lit,"mono: the AC10h=0Eh frame equals the AC10h=0Ch frame");
  $display("frames: mono %h (%0d lit) colour %h (%0d lit)",mono_sum,mono_lit,colour_sum,colour_lit);
  if(failed)$fatal(1,"mode 7 mono emulation: %0d of %0d checks failed",failed,failed+passed);
  $display("PASS mode 7 mono emulation: %0d checks",passed);$finish;
 end
endmodule
