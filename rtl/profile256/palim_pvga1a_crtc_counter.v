// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// PR3 scaling and 18-bit character coordinates; frame snapshots are FPGA policy.
// Font rows above 31 remain explicitly unsupported. Extended CA is not RAM size.
module palim_pvga1a_crtc_counter (
    input wire pixel_ce,
    input wire clk,reset_n,frame_start,line_end,compare_enable,
    input wire [9:0] scan_line,
    input wire [15:0] word_column,
    input wire [199:0] crtc_config,
    input wire [7:0] pr3,
    output wire [17:0] word_address,cursor_address,
    output wire row_end_event,repeat_line,
    output wire [4:0] row_scan,
    output wire config_supported,
    output reg split_active=0,
    output wire [5:0] cursor_start,cursor_end,
    output wire cursor_disabled,
    output wire [1:0] cursor_skew,
    output wire line_compare_event
);
    wire [7:0] r[0:24];
    genvar n;
    generate for(n=0;n<25;n=n+1) begin:fields
        assign r[n]=crtc_config[n*8+:8];
    end endgenerate
    wire [5:0] decoded_preset,decoded_maximum,decoded_cursor_start,decoded_cursor_end;
    wire decoded_double,decoded_disabled;wire [1:0] decoded_skew;
    palim_pvga1a_scan_values values(.pixel_ce(pixel_ce),.crtc_config(crtc_config),.pr3(pr3),
        .preset(decoded_preset),.maximum(decoded_maximum),.cursor_start(decoded_cursor_start),.cursor_end(decoded_cursor_end),
        .double_scan(decoded_double),.cursor_disabled(decoded_disabled),.cursor_skew(decoded_skew));
    reg [5:0] saved_cursor_start=0,saved_cursor_end=0;
    reg saved_disabled=0;reg [1:0] saved_skew=0;
    assign cursor_start=config_supported?(frame_start?decoded_cursor_start:saved_cursor_start):6'b0;
    assign cursor_end=config_supported?(frame_start?decoded_cursor_end:saved_cursor_end):6'b0;
    assign cursor_disabled=config_supported && (frame_start?decoded_disabled:saved_disabled);
    assign cursor_skew=config_supported?(frame_start?decoded_skew:saved_skew):2'b0;
    // No byte panning, word/dword permutation, count-by-2/4 or CGA row remap.
    // Preset larger than maximum is rejected rather than inventing its wrap.
    wire valid_profile= !decoded_preset[5] && !decoded_maximum[5] &&
        r[8][6:5]==0 && decoded_preset<=decoded_maximum &&
        r[20][6:5]==0 && r[23][6] && !r[23][3] && !r[23][2] && r[23][1:0]==3;
    reg supported=0;
    reg [17:0] base=0,saved_cursor=0;
    reg [8:0] stride=0;
    reg [4:0] row=0,maximum=0;
    reg [9:0] line_compare=0;
    reg double_scan=0,repeat_phase=0;
    wire [17:0] start={pr3[4:3],r[12],r[13]};
    wire [17:0] cursor={pr3[4:3],r[14],r[15]};
    assign cursor_address=config_supported?(frame_start?cursor:saved_cursor):18'b0;
    assign repeat_line=config_supported && !frame_start && repeat_phase;
    assign row_end_event=config_supported && !frame_start && line_end &&
        (line_compare_event || ((!double_scan || repeat_phase) && row==maximum));
    assign config_supported=reset_n && (frame_start?valid_profile:supported);
    assign word_address=config_supported?((frame_start?start:base)+{2'b0,word_column}):18'b0;
    assign row_scan=config_supported?(frame_start?decoded_preset[4:0]:row):5'b0;
    assign line_compare_event=config_supported && !frame_start && line_end && compare_enable && scan_line==line_compare;
    always @(posedge clk) if(!reset_n || pixel_ce) begin
        if(!reset_n) begin
            saved_cursor_start<=0;saved_cursor_end<=0;saved_disabled<=0;saved_skew<=0;
            supported<=0;base<=0;saved_cursor<=0;stride<=0;row<=0;maximum<=0;
            line_compare<=0;double_scan<=0;repeat_phase<=0;split_active<=0;
        end else if(frame_start) begin
            saved_cursor_start<=decoded_cursor_start;saved_cursor_end<=decoded_cursor_end;
            saved_disabled<=decoded_disabled;saved_skew<=decoded_skew;
            supported<=valid_profile;base<=start;saved_cursor<=cursor;stride<={r[19],1'b0};
            row<=decoded_preset[4:0];maximum<=decoded_maximum[4:0];double_scan<=decoded_double;
            line_compare<={r[9][6],r[7][4],r[24]};
            repeat_phase<=0;split_active<=0;
        end else if(line_end && supported) begin
            // Current line remains intact; following line begins the lower screen.
            if(line_compare_event) begin
                base<=0;row<=0;repeat_phase<=0;split_active<=1;
            end else begin
                if(double_scan) repeat_phase<=!repeat_phase;
                if(!double_scan || repeat_phase) begin
                    if(row==maximum) begin base<=base+{9'b0,stride};row<=0;end
                    else row<=row+5'd1;
                end
            end
        end
    end
endmodule
