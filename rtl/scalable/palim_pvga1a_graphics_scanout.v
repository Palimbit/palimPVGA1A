// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Capacity-parameterized derivative; see profiles.json and docs/memory-profiles.md.
`timescale 1ns/1ps
// One aligned 128-bit backend response supplies 32 pixels, four words, 16 bytes, 16 logical pixels.
// GC05 selects 256-colour nibble streams before the serializer, loading
// every 8/16/32 dots according to SEQ01. Transport still fetches 32 pixels.
// Lines start at a supported even pan offset; the mode is sampled at the delayed line start.
// No claim about the original chip's DRAM timing. Shared reset must cancel the
// outstanding backend response.
// Caller holds group_addr while video_valid is stalled. Responses cannot stall.
module palim_pvga1a_graphics_scanout #(parameter integer MEMORY_BYTES=262144, parameter integer ADDR_BITS=$clog2(MEMORY_BYTES/4),parameter GROUPS=21,FIFO_DEPTH=8,LEAD_CYCLES=128) (
    input wire pixel_ce,
    input wire clk,reset_n,visible,hsync,vsync,line_start,group_start,stop,
    input wire [5:0] clocking_mode,input wire [6:0] graphics_mode,
    input wire [6:0] groups,input wire full_rate,
    output wire serializer_load,output wire [2:0] serializer_chars,
    input wire [4:0] dot_index,input wire [ADDR_BITS-1:0] group_addr,
    output reg [15:0] fetch_group=0,
    output wire video_valid,video_reserved,output wire [ADDR_BITS-1:0] video_addr,
    input wire video_ready,video_rsp_valid,input wire [127:0] video_rsp_rdata,
    output reg visible_out=0,hsync_out=1,vsync_out=1,
    output reg [3:0] color_index=0,output reg [7:0] packed_index=0,output reg pixel_half=0,output wire fault
);
    localparam PW=$clog2(FIFO_DEPTH),CW=$clog2(FIFO_DEPTH+1);
    wire [9:0] delayed_pixel;
    reg [127:0] current=0;
    wire [127:0] fifo_word;
    reg [PW-1:0] head=0,tail=0;reg [CW-1:0] count=0;
    reg active=0,pending=0,underrun=0,gc_fault=0,started=0;
    reg [6:0] saved_gc=0;
    palim_pvga1a_ce_delay_bram #(.WIDTH(10),.DEPTH(LEAD_CYCLES),
        .RESET_VALUE(10'b0011000000),.RAM_STYLE("M10K, no_rw_check")) pixel_delay(
        .clk(clk),.reset_n(reset_n),
        .advance(pixel_ce && (started || visible || !hsync || !vsync)),
        .data_in({line_start,visible,hsync,vsync,group_start,dot_index}),
        .data_out(delayed_pixel));
    wire [6:0] selected_gc=delayed_pixel[9]?graphics_mode:saved_gc;
    wire gc_supported;
    wire boundary=delayed_pixel[8] && delayed_pixel[5];
    wire pop=boundary && count!=0 && !fault;
    wire serializer_fault;
    assign fault=underrun || serializer_fault || gc_fault;
    assign video_reserved=reset_n && (pending || active && !stop) && !fault;
    assign video_valid=video_reserved && !pending && (count<FIFO_DEPTH || pop) && !line_start && !stop;
    assign video_addr=group_addr;
    wire accept=video_valid && video_ready;
    wire response=video_rsp_valid && (pending || accept);
    wire push=response && !fault;
    palim_pvga1a_fifo_head_bram #(.WIDTH(128),.DEPTH(FIFO_DEPTH),
        .RAM_STYLE("M10K, no_rw_check")) fifo_storage(
        .clk(clk),.reset_n(reset_n),.advance(pixel_ce),.push(push),.pop(pop),
        .head(head),.tail(tail),.data_in(video_rsp_rdata),.data_out(fifo_word));
    wire [127:0] entry=boundary?(count!=0?fifo_word:128'b0):current;
    wire [127:0] ordered_streams,planes_256,planes_16;wire supported_256,supported_16;
    assign ordered_streams=selected_gc[6]?planes_256:planes_16;
    assign gc_supported=selected_gc[6]?supported_256:supported_16;
    palim_pvga1a_streams_256 formatter256(.pixel_ce(pixel_ce),.quad(entry),.graphics_mode(selected_gc),
        .streams(planes_256),.config_supported(supported_256));
    palim_pvga1a_interleave_streams formatter16(.pixel_ce(pixel_ce),.quad(entry),.graphics_mode(selected_gc),
        .streams(planes_16),.config_supported(supported_16));
    wire [7:0] packed_pixel;
    palim_pvga1a_pixels_256 packed_pixels(.pixel_ce(pixel_ce),.quad(entry),.dot(delayed_pixel[4:0]),
        .full_rate(1'b1),.active(delayed_pixel[8]),.mode256(selected_gc[6]),
        .identity_palette(1'b1),.all_planes(1'b1),.dac_index(packed_pixel),.last_dot(),.config_supported());
    // The serializer indexes the unshifted quad from this first-dot offset.
    wire [4:0] load_offset=delayed_pixel[9]?delayed_pixel[4:0]:{delayed_pixel[4:3],3'b0};
    wire [3:0] serialized_pixel;
    palim_pvga1a_pan_load_serializer serializer(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),
        .active_line(delayed_pixel[8] && !full_rate),.line_start(delayed_pixel[9]),
        .clocking_mode(clocking_mode),.dot_index(delayed_pixel[4:0]),
        .load_data(ordered_streams),.load_offset(load_offset),.load_data_valid(!fault && (!boundary || count!=0)),
        .pixel(serialized_pixel),.load_pulse(serializer_load),.load_chars(serializer_chars),
        .config_supported(),.fault(serializer_fault));
    always @(posedge clk) if(!reset_n || pixel_ce)begin
        if(!reset_n)begin
            head<=0;tail<=0;count<=0;active<=0;pending<=0;underrun<=0;gc_fault<=0;saved_gc<=0;started<=0;
            fetch_group<=0;current<=0;
            visible_out<=0;hsync_out<=1;vsync_out<=1;color_index<=0;packed_index<=0;pixel_half<=0;
        end else begin
            // Keep the reset raster during host initialization; start on the
            // first non-idle input without adding a cycle to raster latency.
            if(started || visible || !hsync || !vsync)begin
                started<=1;
            end
            if(delayed_pixel[9])saved_gc<=graphics_mode;
            if(delayed_pixel[8] && !gc_supported)gc_fault<=1;
            visible_out<=delayed_pixel[8];hsync_out<=delayed_pixel[7];vsync_out<=delayed_pixel[6];
            pixel_half<=delayed_pixel[0];
            packed_index<=delayed_pixel[8] && !fault?packed_pixel:0;
            color_index<=delayed_pixel[8] && !fault?
                serialized_pixel:4'b0;
            if(line_start && visible)begin
                // At 40-character timings, the 128-pixel raster pipeline
                // still consumes the prior line after the next input line
                // starts. FIFO entries stay ordered across that overlap.
                // Only unfinished fetching would conflict with the new row.
                if(active || pending)underrun<=1;
                fetch_group<=0;active<=1;
            end
            if(stop)active<=0;
            if(accept)begin
                pending<=1;
                if(group_addr[1:0]!=0)underrun<=1;
            end
            if(video_rsp_valid && !(pending || accept))underrun<=1;
            if(response)begin
                pending<=0;
                if(fetch_group==groups-1)active<=0;else fetch_group<=fetch_group+1'b1;
            end
            if(boundary && count==0)underrun<=1;
            if(push)begin
                if(count==FIFO_DEPTH && !pop)underrun<=1;
                tail<=tail==FIFO_DEPTH-1?0:tail+1'b1;
            end
            if(pop)begin current<=fifo_word;head<=head==FIFO_DEPTH-1?0:head+1'b1;end
            case({push,pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
        end
    end
endmodule
