// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Graphics scanout with the fetched quads kept in block RAM. One aligned
// 128-bit response supplies 32 dots; it is stored as four 32-bit words, one
// per clk, from the cycle of video_rsp_stored, and every dot reads the word
// that holds it: the four plane bits of the planar, interleaved (GC05[5],
// PVGA1A 19-68) or 256-colour (GC05[6]) order, or the byte of a full-rate dot.
// video_rsp_stored must come one clk or more before video_rsp_valid, and
// video_rsp_rdata must stay for four clk cycles from video_rsp_stored on
// (palim_pvga1a_video_transport): each word is then in the RAM before the
// first dot that can read it. The queue holds FIFO_DEPTH quads, as the fetch sequence expects,
// in sixteen places, so the quad on display stays while the next ones arrive.
// One delay RAM carries the raster of the dot and the two window bits of the
// engine for LEAD_CYCLES pixel enables. packed_index is given at full rate
// only, where the attribute controller takes it.
module palim_pvga1a_graphics_scanout_ram #(parameter FIFO_DEPTH=8,LEAD_CYCLES=128,RAM_STYLE="M9K, no_rw_check") (
    input wire pixel_ce,
    input wire clk,reset_n,visible,hsync,vsync,line_start,group_start,stop,
    input wire [5:0] clocking_mode,input wire [6:0] graphics_mode,
    input wire [6:0] groups,input wire full_rate,
    input wire [4:0] dot_index,input wire [15:0] group_addr,
    output reg [15:0] fetch_group=0,
    output wire video_valid,video_reserved,output wire [15:0] video_addr,
    input wire video_ready,video_rsp_valid,video_rsp_stored,input wire [127:0] video_rsp_rdata,
    input wire [1:0] window_in,output wire [1:0] window_out,
    output reg visible_out=0,hsync_out=1,vsync_out=1,
    output reg [3:0] color_index=0,output reg [7:0] packed_index=0,output reg pixel_half=0,output wire fault
);
    localparam CW=$clog2(FIFO_DEPTH+1);
    localparam [11:0] IDLE_RASTER=12'b000011000000;
    // synthesis translate_off
    initial if(FIFO_DEPTH>8)$fatal(1,"The quad RAM has sixteen places");
    // synthesis translate_on
    reg started=0;
    wire running=started || visible || !hsync || !vsync;
    wire [11:0] early;
    reg [11:0] delayed=IDLE_RASTER;
    palim_pvga1a_ce_delay_bram #(.WIDTH(12),.DEPTH(LEAD_CYCLES-1),.RESET_VALUE(IDLE_RASTER),.RAM_STYLE(RAM_STYLE)) raster_delay(
        .clk(clk),.reset_n(reset_n),.advance(pixel_ce),
        .data_in({window_in,running?{line_start,visible,hsync,vsync,group_start,dot_index}:IDLE_RASTER[9:0]}),
        .data_out(early));
    assign window_out=delayed[11:10];
    reg [3:0] head=0,tail=0;reg [CW-1:0] count=0;
    reg active=0,pending=0,failed=0,shown=0;
    reg [6:0] saved_gc=0;reg [5:0] saved_clocking=1;
    wire boundary=delayed[8] && delayed[5];
    wire pop=boundary && count!=0 && !failed;
    assign fault=failed;
    assign video_reserved=reset_n && (pending || active && !stop) && !failed;
    assign video_valid=video_reserved && !pending && (count<FIFO_DEPTH || pop) && !line_start && !stop;
    assign video_addr=group_addr;
    wire accept=video_valid && video_ready;
    wire response=video_rsp_valid && (pending || accept);
    wire push=response && !failed;
    // Four words per quad, written on four consecutive clk edges.
    (* ramstyle=RAM_STYLE *) reg [31:0] words[0:63];
    reg [2:0] write_step=4;reg [3:0] write_place=0;
    wire writing=reset_n && (video_rsp_stored || write_step!=4);
    wire [1:0] write_word=video_rsp_stored?2'd0:write_step[1:0];
    wire [3:0] write_to=video_rsp_stored?tail:write_place;
    always @(posedge clk)begin
        if(!reset_n)begin write_step<=4;write_place<=0;end
        else if(video_rsp_stored)begin write_step<=1;write_place<=tail;end
        else if(write_step!=4)write_step<=write_step+3'd1;
    end
    // The word of the next dot is addressed one clk ahead, on every clk.
    wire [3:0] next_head=pixel_ce && pop?head+4'd1:head;
    wire [9:0] next_dot=pixel_ce?early[9:0]:delayed[9:0];
    wire [3:0] read_place=next_dot[8] && next_dot[5]?next_head:next_head-4'd1;
    wire [1:0] read_word=full_rate?next_dot[3:2]:next_dot[4:3];
    reg [31:0] word;
    always @(posedge clk)begin
        if(writing)words[{write_to,write_word}]<=video_rsp_rdata[write_word*32+:32];
        word<=words[{read_place,read_word}];
    end
    wire [5:0] line_clocking=delayed[9]?clocking_mode:saved_clocking;
    wire clocking_supported=(line_clocking & 6'b101011)==6'b000001;
    wire [6:0] gc=delayed[9]?graphics_mode:saved_gc;
    wire empty=boundary?count==0:!shown;
    wire [2:0] dot=delayed[2:0];
    wire [3:0] stream;
    genvar p;
    generate for(p=0;p<4;p=p+1)begin:plane
        wire planar=word[p*8+7-dot];
        wire interleaved=word[((p/2)*2+dot[2])*8+6-2*dot[1:0]+(p%2)];
        wire paired=word[dot[2:1]*8+(dot[0]?0:4)+p];
        assign stream[p]=gc[6]?paired:gc[5]?interleaved:planar;
    end endgenerate
    wire show=delayed[8] && !failed && !empty;
    always @(posedge clk) if(!reset_n || pixel_ce)begin
        if(!reset_n)begin
            head<=0;tail<=0;count<=0;active<=0;pending<=0;failed<=0;shown<=0;saved_gc<=0;saved_clocking<=1;started<=0;
            fetch_group<=0;delayed<=IDLE_RASTER;
            visible_out<=0;hsync_out<=1;vsync_out<=1;color_index<=0;packed_index<=0;pixel_half<=0;
        end else begin
            if(running)started<=1;
            delayed<=early;
            if(delayed[9])begin saved_gc<=graphics_mode;saved_clocking<=clocking_mode;end
            visible_out<=delayed[8];hsync_out<=delayed[7];vsync_out<=delayed[6];
            pixel_half<=delayed[0];
            packed_index<=show && full_rate && gc[6] && !delayed[4]?word[delayed[1:0]*8+:8]:8'd0;
            color_index<=show && !full_rate && clocking_supported?stream:4'b0;
            if(delayed[8] && !full_rate && !clocking_supported)failed<=1;
            if(line_start && visible)begin
                if(active || pending)failed<=1;
                fetch_group<=0;active<=1;
            end
            if(stop)active<=0;
            if(accept)begin
                pending<=1;
                if(group_addr[1:0]!=0)failed<=1;
            end
            if(video_rsp_valid && !(pending || accept))failed<=1;
            if(response)begin
                pending<=0;
                if(fetch_group==groups-1)active<=0;else fetch_group<=fetch_group+1'b1;
            end
            if(boundary && count==0)failed<=1;
            if(push)begin
                if(count==FIFO_DEPTH && !pop)failed<=1;
                tail<=tail+4'd1;
            end
            if(pop)begin shown<=1;head<=head+4'd1;end
            case({push,pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
        end
    end
endmodule
