// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
module monitor_sense_tb #(parameter COLOR_LOAD=7);
 reg [17:0] rgb=0;wire [7:0] color,mono,absent;
 palim_pvga1a_monitor_sense #(.MONITOR_LOAD(COLOR_LOAD)) c(.dac_zero(rgb),.status(color));
 palim_pvga1a_monitor_sense #(.MONITOR_LOAD(2)) m(.dac_zero(rgb),.status(mono));
 palim_pvga1a_monitor_sense #(.MONITOR_LOAD(0)) a(.dac_zero(rgb),.status(absent));
 integer checks=0;
 task sample(input integer r,g,b,input [7:0] wanted_color,wanted_mono,wanted_absent);
 begin
  rgb={6'(r),6'(g),6'(b)};#1;
  if(color!==wanted_color || mono!==wanted_mono || absent!==wanted_absent)
   $fatal(1,"sense RGB=%h color=%h mono=%h absent=%h",rgb,color,mono,absent);
  checks++;
 end endtask
 initial begin
  // Values below are the BIOS probe vectors captured from original firmware.
  sample(18,18,18,16,0,0);
  sample(4,16,4,16,16,0);
  sample(4,4,4,16,16,16);
  sample(16,4,4,16,0,0);
  sample(4,4,16,16,0,0);
  sample(16,16,16,16,0,0);
  sample(0,0,0,16,16,16);
  // Independent nominal boundaries and all high DAC values remain detectable.
  sample(31,31,31,16,0,0);
  sample(32,0,0,0,0,0);
  sample(0,32,0,0,0,0);
  sample(0,0,32,0,0,0);
  sample(63,63,63,0,0,0);
  $display("PASS monitor load profiles %0d vectors",checks);$finish;
 end
endmodule
