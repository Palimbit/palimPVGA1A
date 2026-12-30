// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Raw planes are indexed instead of shifted at load: load_data is the
// unshifted quad and load_offset the first dot; the pixel stream is unchanged.
`timescale 1ns/1ps
// PVGA1A SEQ01[4,2], datasheet 19-51: load every 1/2/4 character clocks.
// Partial first load admits an even nibble offset; later loads stay aligned.
// Bounded 256-colour consumer. The line snapshot and MSB-first plane streams
// are this adapter's interface contract, not a claim about internal chip latches.
module palim_pvga1a_pan_load_serializer (
    input wire pixel_ce,
    input wire clk,reset_n,active_line,line_start,
    input wire [5:0] clocking_mode,input wire [4:0] dot_index,
    input wire [127:0] load_data,input wire load_data_valid,input wire [4:0] load_offset,
    output wire [3:0] pixel,output wire load_pulse,
    output wire [2:0] load_chars,output wire config_supported,
    output reg fault=0
);
    reg [5:0] mode=1;
    wire [5:0] selected=line_start?clocking_mode:mode;
    assign config_supported=(selected & 6'b101011)==6'b000001;
    assign load_chars=selected[4]?3'd4:selected[2]?3'd2:3'd1;
    assign load_pulse=active_line && config_supported &&
        (line_start || (selected[4]?dot_index==0:selected[2]?dot_index[3:0]==0:dot_index[2:0]==0));
    // Store each unshifted plane only at load. A common bit position and
    // remaining count reproduce the masked, zero-filled 32-bit shift streams.
    reg [31:0] planes[0:3];reg [5:0] position=0,remaining=0;
    wire [5:0] load_length=selected[4]?6'd32:selected[2]?6'd16:6'd8;
    genvar p;
    generate for(p=0;p<4;p=p+1)begin:plane
        wire live_bit=load_data[p*32+(31-load_offset)];
        wire saved_bit=remaining!=0 && !position[5] ? planes[p][5'd31-position[4:0]]:1'b0;
        assign pixel[p]=active_line && config_supported && !fault?
            (load_pulse?(load_data_valid?live_bit:1'b0):saved_bit):1'b0;
        initial planes[p]=0;
        always @(posedge clk)if(!reset_n || pixel_ce)begin
            if(!reset_n)planes[p]<=0;
            else if(active_line && load_pulse)planes[p]<=load_data[p*32+:32];
        end
    end endgenerate
    always @(posedge clk)if(!reset_n || pixel_ce)begin
        if(!reset_n)begin position<=0;remaining<=0;end
        else if(active_line)begin
            if(load_pulse)begin position<={1'b0,load_offset}+6'd1;remaining<=load_length-6'd1;end
            else if(remaining!=0)begin position<=position+6'd1;remaining<=remaining-6'd1;end
        end
    end
    always @(posedge clk) if(!reset_n || pixel_ce)begin
        if(!reset_n)begin mode<=1;fault<=0;end
        else begin
            if(line_start)mode<=clocking_mode;
            if(active_line && (!config_supported || (load_pulse && !load_data_valid)))fault<=1;
        end
    end
endmodule
