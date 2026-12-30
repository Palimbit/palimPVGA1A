// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Board-side monitor sense for a core that sets MONITOR_DETECT_INPUT=1. It
// is not part of the PVGA1A: the chip only samples its DA15 pin (19-8, 19-47).
// On a board the level on that pin comes from the RAMDAC outputs, the sense
// circuit and the monitor's loading. This adapter follows the CPU writes of
// DAC entry 0 (3C8h index, 3C9h red, green, blue) on the controller's bus and
// compares that colour with palim_pvga1a_monitor_sense for the given
// MONITOR_LOAD. Its output goes to the controller's monitor_detect input. It
// gives the same Input Status 0 bit 4 as the controller's built-in comparator
// with the same load.
module palim_pvga1a_monitor_detect #(parameter [2:0] MONITOR_LOAD=3'b111)(
 input wire clk,reset_n,
 input wire io_write,              // one accepted I/O write to the controller
 input wire [19:0] io_addr,input wire [7:0] io_data,
 output wire monitor_detect
);
 reg [7:0] dac_index;reg [1:0] dac_component;reg [17:0] dac_zero;
 always @(posedge clk)begin
  if(!reset_n)begin dac_index<=0;dac_component<=0;dac_zero<=0;end
  else if(io_write)begin
   if(io_addr==20'h3c8)begin dac_index<=io_data;dac_component<=0;end
   if(io_addr==20'h3c9)begin
    if(dac_index==0)case(dac_component)0:dac_zero[17:12]<=io_data[5:0];1:dac_zero[11:6]<=io_data[5:0];2:dac_zero[5:0]<=io_data[5:0];default:begin end endcase
    if(dac_component==2)begin dac_component<=0;dac_index<=dac_index+1'b1;end else dac_component<=dac_component+1'b1;
   end
  end
 end
 // Only bit 4 of the comparator's status byte is the sense level.
 wire [7:0] sense_unused_other_bits;
 palim_pvga1a_monitor_sense #(.MONITOR_LOAD(MONITOR_LOAD)) sense(.dac_zero(dac_zero),.status(sense_unused_other_bits));
 assign monitor_detect=sense_unused_other_bits[4];
endmodule
