// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Capacity-parameterized derivative; see profiles.json and docs/memory-profiles.md.
// Restore contiguous serializer words from the native odd/even VRAM layout.
// Sparse mode gathers words 0/2 from two adjacent BL8 responses. Other modes
// use one response per request, without remapping.
// source_font travels with the request (glyph request: planes 2 and 3 only).
module palim_pvga1a_video_gather #(parameter integer MEMORY_BYTES=262144, parameter integer ADDR_BITS=$clog2(MEMORY_BYTES/4)) (
 input wire clk,reset_n,sparse,
 input wire [1:0] organization,
 input wire [1:0] display_format, // 0=raw/byte (also text), 1=word, 2=dword
 input wire source_valid,source_reserved,input wire [ADDR_BITS-1:0] source_addr,
 output wire source_ready,output reg source_rsp=0,output reg [127:0] source_data=0,
 output wire video_valid,video_reserved,output wire [ADDR_BITS-1:0] video_addr,
 input wire video_ready,video_rsp,input wire [127:0] video_data,
 output wire idle,output reg fault=0,
 input wire source_font,output reg video_font=0
);
 localparam IDLE=0,REQ0=1,WAIT0=2,REQ1=3,WAIT1=4,EXT_REQ=5,EXT_WAIT=6;
 reg [2:0] state=IDLE;reg sparse_hold=0;reg [ADDR_BITS-1:0] address_hold=0;
 wire [ADDR_BITS-1:0] organization_mask=organization<2?ADDR_BITS'(18'h0ffff):
  organization==2?ADDR_BITS'(18'h1ffff):{ADDR_BITS{1'b1}};
 reg [ADDR_BITS-1:0] mask_hold={ADDR_BITS{1'b1}};
 reg [63:0] first_half=0;
 reg [1:0] format_hold=0,organization_hold=0,index_hold=0;
 reg [127:0] expanded_data=0;
 // The inverse in display_address is undone only at the memory boundary.
 // Raw MA remains the common storage key for CPU, text and graphics, even
 // after a format change. Word needs two quads; dword needs four.
 function [ADDR_BITS-1:0] expanded_ma(input [ADDR_BITS-1:0] logical_addr);
  reg [17:0] ca,ma;
  begin
   ca=18'(logical_addr);
   if(organization_hold==2)
    ma=format_hold==1?{1'b0,ca[16],ca[14:0],ca[15]}:{1'b0,ca[16],ca[13:0],ca[15:14]};
   else ma=format_hold==1?{ca[16:0],ca[17]}:{ca[15:0],ca[17:16]};
   expanded_ma=ADDR_BITS'(ma)&mask_hold;
  end
 endfunction
 wire [ADDR_BITS-1:0] expanded_word=expanded_ma(address_hold+ADDR_BITS'(index_hold));
 wire [ADDR_BITS-1:0] expanded_quad={expanded_word[ADDR_BITS-1:2],2'b0};
 wire expanded_active=state==EXT_REQ || state==EXT_WAIT;
 reg [127:0] assembled;
 integer lane;
 reg [ADDR_BITS-1:0] lane_ma;
 always @*begin
  assembled=expanded_data;lane_ma=0;
  for(lane=0;lane<4;lane=lane+1)begin
   lane_ma=expanded_ma(address_hold+ADDR_BITS'(lane));
   if({lane_ma[ADDR_BITS-1:2],2'b0}==expanded_quad)
    assembled[lane*32+:32]=video_data[lane_ma[1:0]*32+:32];
  end
 end
 assign idle=state==IDLE && !source_rsp;
 assign source_ready=reset_n && idle;
 assign video_valid=reset_n && (state==REQ0 || state==REQ1 || state==EXT_REQ);
 assign video_reserved=reset_n && (source_reserved || !idle);
 assign video_addr=expanded_active?expanded_quad:
  (address_hold+(state==REQ1 || state==WAIT1?ADDR_BITS'(4):ADDR_BITS'(0))) & mask_hold;
 wire accepted=video_valid && video_ready;
 wire response=video_rsp && (state==WAIT0 || state==WAIT1 || state==EXT_WAIT || accepted);
 always @(posedge clk)begin
  if(!reset_n)begin state<=IDLE;sparse_hold<=0;address_hold<=0;mask_hold<={ADDR_BITS{1'b1}};first_half<=0;source_rsp<=0;source_data<=0;fault<=0;
   format_hold<=0;organization_hold<=0;index_hold<=0;expanded_data<=0;end
  else begin
   source_rsp<=0;
   if(video_rsp && !response)fault<=1;
   case(state)
    IDLE:if(source_valid && source_ready)begin
     sparse_hold<=sparse;mask_hold<=organization_mask;video_font<=source_font;
     format_hold<=display_format;organization_hold<=organization;index_hold<=0;expanded_data<=0;
     if(MEMORY_BYTES>262144 && organization[1] && display_format!=0)begin
      address_hold<=source_addr & organization_mask;state<=EXT_REQ;
      if(source_addr[1:0]!=0 || display_format==3 || sparse)fault<=1;
     end else begin
      address_hold<=(sparse?{source_addr[ADDR_BITS-2:0],1'b0}:source_addr) & organization_mask;state<=REQ0;
     end
    end
    REQ0:if(accepted)state<=WAIT0;
    REQ1:if(accepted)state<=WAIT1;
    EXT_REQ:if(accepted)state<=EXT_WAIT;
   endcase
   if(response)begin
    if(expanded_active)begin
     expanded_data<=assembled;
     if(index_hold==(format_hold==1?2'd2:2'd3))begin source_data<=assembled;source_rsp<=1;state<=IDLE;end
     else begin index_hold<=index_hold+(format_hold==1?2'd2:2'd1);state<=EXT_REQ;end
    end
    else if(!sparse_hold)begin source_data<=video_data;source_rsp<=1;state<=IDLE;end
    else if(state==WAIT0 || state==REQ0)begin first_half<={video_data[95:64],video_data[31:0]};state<=REQ1;end
    else begin source_data<={video_data[95:64],video_data[31:0],first_half};source_rsp<=1;state<=IDLE;end
   end
  end
 end
endmodule
