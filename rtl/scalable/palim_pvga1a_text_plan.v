// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Capacity-parameterized derivative; see profiles.json and docs/memory-profiles.md.
`timescale 1ns/1ps
// Lookahead over the CRTC counter/formatter. One descriptor
// per glyph-row segment: begin/end raster line,counter base,initial glyph scan.
// Snapshot config at begin_frame (during vertical blanking).
// The byte panning of CRT08 bits 6-5 (19-58) is the first character of every row.
// A descriptor holds under backpressure. No framebuffer or historical latch
// timing claim. 80-column glyph consumer accepts up to 32 scans and tracks explicit row boundaries.
module palim_pvga1a_text_plan #(parameter integer MEMORY_BYTES=262144, parameter integer ADDR_BITS=$clog2(MEMORY_BYTES/4)) (
    input wire pixel_ce,
    input wire clk,reset_n,begin_frame,
    input wire [199:0] crtc_config,input wire [9:0] display_height,
    input wire [1:0] pr1_high,
    input wire [7:0] pr3,
    output reg [4:0] maximum_scan=0,
    output reg double_scan=0,
    output reg [1:0] descriptor_pr1=0,
    output wire descriptor_valid,
    input wire descriptor_ready,
    output reg [17:0] counter_base=0,
    output reg [9:0] begin_line=0,end_line=0,
    output reg [4:0] first_scan=0,
    output reg [7:0] mode_control=0,
    output reg finished=0,fault=0
);
    localparam IDLE=0,START=1,WALK=2,CHECK=3,PUBLISH=4;
    reg [2:0] state=IDLE;
    reg [199:0] saved_config=0;reg [9:0] virtual_line=0;
    reg split_pending=0;reg [7:0] saved_pr3=0;
    wire [5:0] decoded_max=pr3[2]?{crtc_config[9*8+:5],1'b0}:{1'b0,crtc_config[9*8+:5]};
    wire [17:0] counter;wire [ADDR_BITS-1:0] ma;wire boundary;wire [4:0] scan;
    wire supported,compare;
    palim_pvga1a_display_address #(.BYTE_PANNING(1),.MEMORY_BYTES(MEMORY_BYTES),.ADDR_BITS(ADDR_BITS)) addresses(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.frame_start(state==START),
        .line_end(state==WALK),.compare_enable(!saved_config[23*8+2] || virtual_line[0]),
        .scan_line(saved_config[23*8+2]?{1'b0,virtual_line[9:1]}:virtual_line),.character_column({14'b0,saved_config[8*8+5+:2]}),
        .crtc_config(saved_config),.pr1_high(descriptor_pr1),.pr3(saved_pr3),.row_end_event(boundary),.repeat_line(),.cursor_address(),.counter_address(counter),.memory_address(),.plane_addr(ma),
        .quad_addr(),.quad_word(),.row_scan(scan),.config_supported(supported),.split_active(),.line_compare_event(compare));
    assign descriptor_valid=reset_n && !fault && state==PUBLISH;
    always @(posedge clk) if(!reset_n || pixel_ce) begin
        if(!reset_n)begin
            state<=IDLE;descriptor_pr1<=0;maximum_scan<=0;double_scan<=0;saved_pr3<=0;saved_config<=0;virtual_line<=0;split_pending<=0;
            counter_base<=0;begin_line<=0;end_line<=0;first_scan<=0;mode_control<=0;finished<=0;fault<=0;
        end else if(begin_frame)begin
            if(state!=IDLE)fault<=1;
            else begin
                saved_config<=crtc_config;saved_pr3<=pr3;maximum_scan<=decoded_max[4:0];double_scan<=crtc_config[9*8+7];descriptor_pr1<=pr1_high;state<=START;virtual_line<=0;finished<=0;
                // Up to 32 scans; explicit row-end distinguishes repeats and stride0.
                if(decoded_max[5] ||
                   crtc_config[20*8+5+:2]!=0 || (crtc_config[23*8+:4] & 4'b1011)!=3)fault<=1;
            end
        end else if(!fault)begin
            case(state)
                START:begin
                    if(!supported)fault<=1;
                    counter_base<=counter;begin_line<=0;first_scan<=scan;
                    mode_control<=saved_config[23*8+:8];state<=WALK;
                end
                WALK:begin virtual_line<=virtual_line+1'b1;split_pending<=boundary;state<=CHECK;end
                CHECK:begin
                    if(!supported)fault<=1;
                    if(virtual_line==display_height || counter!=counter_base || split_pending)begin
                        end_line<=virtual_line;state<=PUBLISH;
                    end else state<=WALK;
                end
                PUBLISH:if(descriptor_ready)begin
                    if(end_line==display_height)begin finished<=1;state<=IDLE;end
                    else begin counter_base<=counter;begin_line<=virtual_line;first_scan<=scan;state<=WALK;end
                end
                default:begin end
            endcase
        end
    end
endmodule
