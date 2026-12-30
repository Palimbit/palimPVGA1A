// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Capacity-parameterized derivative; see profiles.json and docs/memory-profiles.md.
// Bridge a pixel-enabled consumer to the always-running native VRAM port.
// Accepted requests and responses are retained across disabled pixel cycles.
// Only cold reset cancels work. Mode changes must wait for idle before reset.
// source_font travels with the address (glyph request: planes 2 and 3 only).
module palim_pvga1a_video_port #(parameter integer MEMORY_BYTES=262144, parameter integer ADDR_BITS=$clog2(MEMORY_BYTES/4)) (
 input wire clk,reset_n,pixel_ce,
 input wire source_valid,source_reserved,input wire [ADDR_BITS-1:0] source_addr,
 output wire source_ready,source_rsp,output wire [127:0] source_data,
 output wire video_valid,video_reserved,output wire [ADDR_BITS-1:0] video_addr,
 input wire video_ready,video_rsp,input wire [127:0] video_data,
 output wire idle,output reg fault=0,
 input wire source_font,output reg video_font=0
);
 localparam IDLE=0,ISSUE=1,WAIT_RESPONSE=2,HOLD_RESPONSE=3;
 reg [1:0] state=IDLE;reg [ADDR_BITS-1:0] address_hold=0;
 reg [127:0] response_hold=0;
 assign idle=state==IDLE;
 assign source_ready=reset_n && idle && pixel_ce;
 assign source_rsp=reset_n && state==HOLD_RESPONSE && pixel_ce;
 assign source_data=response_hold;
 assign video_valid=reset_n && state==ISSUE;
 assign video_reserved=reset_n && (source_reserved || !idle);
 assign video_addr=address_hold;
 always @(posedge clk)begin
  if(!reset_n)begin state<=IDLE;address_hold<=0;response_hold<=0;fault<=0;end
  else begin
   if(video_rsp && !(state==WAIT_RESPONSE || state==ISSUE && video_ready))fault<=1;
   case(state)
    IDLE:if(source_valid && source_ready)begin address_hold<=source_addr;video_font<=source_font;state<=ISSUE;end
    ISSUE:if(video_ready)begin
     if(video_rsp)begin response_hold<=video_data;state<=HOLD_RESPONSE;end
     else state<=WAIT_RESPONSE;
    end
    WAIT_RESPONSE:if(video_rsp)begin response_hold<=video_data;state<=HOLD_RESPONSE;end
    HOLD_RESPONSE:if(pixel_ce)state<=IDLE;
   endcase
  end
 end
endmodule
