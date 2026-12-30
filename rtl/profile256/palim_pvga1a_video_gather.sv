// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Restore contiguous serializer words from the native odd/even VRAM layout.
// Sparse mode gathers words 0/2 from two adjacent BL8 responses. Other modes
// use one response per request, without remapping.
module palim_pvga1a_video_gather (
 input wire clk,reset_n,sparse,
 input wire source_valid,source_reserved,input wire [15:0] source_addr,
 output wire source_ready,output reg source_rsp=0,output reg [127:0] source_data=0,
 output wire video_valid,video_reserved,output wire [15:0] video_addr,
 input wire video_ready,video_rsp,input wire [127:0] video_data,
 output wire idle,output reg fault=0
);
 localparam IDLE=0,REQ0=1,WAIT0=2,REQ1=3,WAIT1=4;
 reg [2:0] state=IDLE;reg sparse_hold=0;reg [15:0] address_hold=0;
 reg [63:0] first_half=0;
 assign idle=state==IDLE && !source_rsp;
 assign source_ready=reset_n && idle;
 assign video_valid=reset_n && (state==REQ0 || state==REQ1);
 assign video_reserved=reset_n && (source_reserved || !idle);
 assign video_addr=address_hold+(state==REQ1 || state==WAIT1?16'd4:16'd0);
 wire accepted=video_valid && video_ready;
 wire response=video_rsp && (state==WAIT0 || state==WAIT1 || accepted);
 always @(posedge clk)begin
  if(!reset_n)begin state<=IDLE;sparse_hold<=0;address_hold<=0;first_half<=0;source_rsp<=0;source_data<=0;fault<=0;end
  else begin
   source_rsp<=0;
   if(video_rsp && !response)fault<=1;
   case(state)
    IDLE:if(source_valid && source_ready)begin
     sparse_hold<=sparse;address_hold<=sparse?{source_addr[14:0],1'b0}:source_addr;state<=REQ0;
    end
    REQ0:if(accepted)state<=WAIT0;
    REQ1:if(accepted)state<=WAIT1;
   endcase
   if(response)begin
    if(!sparse_hold)begin source_data<=video_data;source_rsp<=1;state<=IDLE;end
    else if(state==WAIT0 || state==REQ0)begin first_half<={video_data[95:64],video_data[31:0]};state<=REQ1;end
    else begin source_data<={video_data[95:64],video_data[31:0],first_half};source_rsp<=1;state<=IDLE;end
   end
  end
 end
endmodule
