// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// The pixel-enabled request port and the odd/even gather of the display
// fetch path with one 128-bit response register for both. Requests,
// responses, idle and fault flags keep the cycles of palim_pvga1a_video_port
// followed by palim_pvga1a_video_gather.
// source_data is complete from the cycle of source_stored, one clk after the
// last native response of the request, and stays until the next response:
// at least four clk cycles from source_stored on. source_rsp is given with
// pixel_ce, two or more cycles after the native response and so one or more
// after source_stored.
module palim_pvga1a_video_transport (
 input wire clk,reset_n,pixel_ce,sparse,
 input wire source_valid,source_reserved,input wire [15:0] source_addr,
 output wire source_ready,source_rsp,output reg source_stored=0,output reg [127:0] source_data=0,
 output wire video_valid,video_reserved,output wire [15:0] video_addr,
 input wire video_ready,video_rsp,input wire [127:0] video_data,
 output wire port_idle,gather_idle,output reg port_fault=0,gather_fault=0
);
 localparam IDLE=0,ISSUE=1,WAIT_RESPONSE=2,HOLD_RESPONSE=3;
 localparam REQ0=1,WAIT0=2,REQ1=3,WAIT1=4;
 reg [1:0] port_state=IDLE;reg [15:0] port_address=0;
 reg [2:0] state=IDLE;reg sparse_hold=0;reg [15:0] address_hold=0;
 assign port_idle=port_state==IDLE;
 assign gather_idle=state==IDLE && !source_stored;
 wire gather_ready=reset_n && gather_idle;
 wire port_valid=reset_n && port_state==ISSUE;
 wire port_reserved=reset_n && (source_reserved || !port_idle);
 assign source_ready=reset_n && port_idle && pixel_ce;
 assign source_rsp=reset_n && port_state==HOLD_RESPONSE && pixel_ce;
 assign video_valid=reset_n && (state==REQ0 || state==REQ1);
 assign video_reserved=reset_n && (port_reserved || !gather_idle);
 assign video_addr=address_hold+(state==REQ1 || state==WAIT1?16'd4:16'd0);
 wire accepted=video_valid && video_ready;
 wire response=video_rsp && (state==WAIT0 || state==WAIT1 || accepted);
 wire [63:0] half={video_data[95:64],video_data[31:0]};
 always @(posedge clk)begin
  if(!reset_n)begin
   port_state<=IDLE;port_address<=0;port_fault<=0;
   state<=IDLE;sparse_hold<=0;address_hold<=0;source_stored<=0;source_data<=0;gather_fault<=0;
  end else begin
   if(source_stored && !(port_state==WAIT_RESPONSE || port_state==ISSUE && gather_ready))port_fault<=1;
   case(port_state)
    IDLE:if(source_valid && source_ready)begin port_address<=source_addr;port_state<=ISSUE;end
    ISSUE:if(gather_ready)port_state<=source_stored?HOLD_RESPONSE:WAIT_RESPONSE;
    WAIT_RESPONSE:if(source_stored)port_state<=HOLD_RESPONSE;
    HOLD_RESPONSE:if(pixel_ce)port_state<=IDLE;
   endcase
   source_stored<=0;
   if(video_rsp && !response)gather_fault<=1;
   case(state)
    IDLE:if(port_valid && gather_ready)begin
     sparse_hold<=sparse;address_hold<=sparse?{port_address[14:0],1'b0}:port_address;state<=REQ0;
    end
    REQ0:if(accepted)state<=WAIT0;
    REQ1:if(accepted)state<=WAIT1;
    default:begin end
   endcase
   if(response)begin
    if(!sparse_hold)begin source_data<=video_data;source_stored<=1;state<=IDLE;end
    else if(state==WAIT0 || state==REQ0)begin source_data[63:0]<=half;state<=REQ1;end
    else begin source_data[127:64]<=half;source_stored<=1;state<=IDLE;end
   end
  end
 end
endmodule
