// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Horizontal retrace of palim_pvga1a_timing against the CRT04/CRT05
// description (19-57): the pulse starts at character count CRT04, ends where
// the count matches CRT05[4:0] (on the next line when that is past the total)
// and CRT05[6:5] delays both edges by 0-3 character clocks. The expected
// signal is built independently: the undelayed pulse is evaluated at the
// position the delay moves back to, modulo the line. Four line layouts, every
// delay, 7-10 dot characters and both polarities; each fixture prints PASS or
// FAIL with its name, and the run fails at the end if any failed.
// "corrected" fixtures are the layouts whose delayed end passes the line
// total; "control" fixtures are all the others. Authored register
// values only.
module crt05_wrap_tb;
 reg clk=0;always #5 clk=~clk;
 reg pixel_ce=1,reset_n=0,run=0,load_config=0;
 reg [199:0] crtc_config=0;reg [7:0] miscellaneous_output=0;reg [5:0] clocking_mode=0;reg [3:0] character_dots=9;
 wire config_supported,visible,hsync,vsync,frame_start,physical_line_odd;wire [11:0] x;wire [10:0] y,physical_y;
 palim_pvga1a_timing dut(.*);
 integer layout,delay,dots,pol,ht,hd,hs,he,px,row,back,want,failed=0,passed=0,samples=0;
 reg ok;reg [8*72-1:0] name;
 // Layout 0 has the line of the 40-column BIOS modes (CRT00 2Dh, CRT01 27h,
 // CRT04 2Bh, CRT05 A0h with delay 1). he is the end character count.
 task setup(input integer which,d,cd,p);
 begin
  @(negedge clk);reset_n=0;run=0;pixel_ce=1;load_config=0;crtc_config=0;character_dots=4'(cd);clocking_mode=0;
  ht=which==0?50:100;hd=which==0?40:80;
  case(which)0:begin hs=43;he=64;end 1:begin hs=84;he=96;end 2:begin hs=98;he=99;end default:begin hs=90;he=100;end endcase
  crtc_config[0+:8]=8'(ht-5);crtc_config[8+:8]=8'(hd-1);crtc_config[4*8+:8]=8'(hs);crtc_config[5*8+:8]=8'((d<<5)|(he&31));
  crtc_config[6*8+:8]='hbf;crtc_config[7*8+:8]='h1f;crtc_config[16*8+:8]='h9c;crtc_config[17*8+:8]='hae;
  crtc_config[18*8+:8]='h8f;crtc_config[23*8+:8]='ha3;miscellaneous_output=8'((p<<6)|'h80);
  repeat(2)@(negedge clk);reset_n=1;load_config=1;@(negedge clk);load_config=0;run=1;
 end endtask
 // The undelayed pulse at character position c of a line; the end past the
 // total falls on the next line at the CRT05[4:0] count.
 function automatic integer pulse(input integer c);
  integer e;begin e=he>ht?(he&31):he;pulse=e<=hs?(c>=hs||c<e):(c>=hs&&c<e);end
 endfunction
 initial begin
  for(layout=0;layout<4;layout=layout+1)for(delay=0;delay<4;delay=delay+1)
   for(dots=7;dots<=10;dots=dots+1)for(pol=0;pol<2;pol=pol+1)begin
    setup(layout,delay,dots,pol);ok=config_supported;
    for(row=0;row<2&&ok;row=row+1)for(px=0;px<ht*dots&&ok;px=px+1)begin
     back=(px+ht*dots-delay*dots)%(ht*dots);
     want=pulse(back/dots)^pol;
     #1;if(x!=px||y!=row||visible!==(px<hd*dots)||hsync!==want[0]||vsync!==1'b1)ok=0;
     samples=samples+1;
     if(px%7==0)begin pixel_ce=0;@(negedge clk);#1;if(x!=px||y!=row)ok=0;end
     pixel_ce=1;@(negedge clk);
    end
    $sformat(name,"%0s: layout %0d delay %0d dots %0d polarity %0d",
      (delay!=0&&he+delay>ht)?"corrected":"control",layout,delay,dots,pol);
    if(ok)passed=passed+1;else failed=failed+1;
    $display("%0s %0s",ok?"PASS":"FAIL",name);
   end
  // A zero-width pulse (CRT05[4:0] equal to CRT04[4:0]) stays refused.
  @(negedge clk);reset_n=0;run=0;repeat(2)@(negedge clk);reset_n=1;
  crtc_config[5*8+:5]=crtc_config[4*8+:5];load_config=1;@(negedge clk);load_config=0;
  if(config_supported)begin failed=failed+1;$display("FAIL control: zero-width retrace refused");end
  else begin passed=passed+1;$display("PASS control: zero-width retrace refused");end
  if(failed)$fatal(1,"CRT05 retrace: %0d of %0d checks failed",failed,failed+passed);
  $display("PASS CRT05 retrace: %0d checks, %0d samples",passed,samples);$finish;
 end
endmodule
