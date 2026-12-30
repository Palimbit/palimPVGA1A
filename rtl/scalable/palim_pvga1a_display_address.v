// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Capacity-parameterized derivative; see profiles.json and docs/memory-profiles.md.
`timescale 1ns/1ps
// Integrated FPGA address adapter. character_column counts character-clock
// positions from zero each scanline; it is not an already divided RAM offset.
// Internal row stride is 2*CRT13 counter units. Formatting gives the documented
// byte/word MA strides away from wrap/substitution boundaries (PVGA1A 19-61).
// PR1=00/01 retains the
// 256KiB contract. PR1=10/11 uses raw MA storage; graphics packets carry
// inverse-formatted counter coordinates, restored by the gather at fetch.
// This permutation retains substituted page bits; ambiguous word wrap is rejected.
// Byte/word MA -> plane index; DWORD -> {MA1:0,MA15:2} (project storage
// contract). With PR1=00 MA1:0 repeat CA13:12 (19-87) and are left out.
// PR0A/B affect the CPU aperture only and are intentionally absent here.
module palim_pvga1a_display_address #(parameter integer MEMORY_BYTES=262144, parameter integer ADDR_BITS=$clog2(MEMORY_BYTES/4),parameter BYTE_PANNING=0) (
    input wire pixel_ce,
    input wire clk,reset_n,frame_start,line_end,compare_enable,
    input wire [9:0] scan_line,
    input wire [15:0] character_column,
    input wire [199:0] crtc_config,
    input wire [1:0] pr1_high,
    input wire [7:0] pr3,
    output wire [17:0] counter_address,cursor_address,
    output wire row_end_event,repeat_line,
    output wire [ADDR_BITS-1:0] memory_address,plane_addr,
    output wire [4:0] row_scan,
    output wire [ADDR_BITS-1:0] quad_addr,
    output wire [1:0] quad_word,
    output wire config_supported,split_active,line_compare_event
);
    wire [7:0] underline=crtc_config[20*8+:8];
    wire [7:0] mode=crtc_config[23*8+:8];
    // Divisor combinations outside the documented byte/word and doubleword
    // uses are rejected, rather than choosing an undocumented precedence.
    wire divider_supported=!(underline[5] && !underline[6]) &&
                           !(mode[3] && underline[6]);
    reg saved_supported=0;
    reg [6:0] saved_underline=0;
    reg [7:0] saved_mode=0;
    reg [1:0] saved_pr1=0;
    wire [6:0] active_underline=frame_start?underline[6:0]:saved_underline;
    wire [7:0] active_mode=frame_start?mode:saved_mode;
    wire [1:0] active_pr1=frame_start?pr1_high:saved_pr1;
    wire [15:0] column=active_underline[5]?(character_column>>2):
                      active_mode[3]?(character_column>>1):character_column;
    // The row/split engine works in counter coordinates; byte/word
    // formatting is applied separately.
    reg [199:0] counter_config;
    always @* begin
        counter_config=crtc_config;
        // Opt-in serializer consumes CRT08 byte offset separately, before PEL
        // shift. Caller must validate its multiple-shift mode. Row preset stays.
        if(BYTE_PANNING) counter_config[8*8+5+:2]=0;
        counter_config[20*8+5+:2]=0;
        counter_config[23*8+2]=0; // Physical row clock stays independent of divided vertical timing.
        counter_config[23*8+6]=1;
        counter_config[23*8+3]=0;
        counter_config[23*8+:2]=3;
    end
    wire counter_supported,format_supported,counter_split,counter_compare;
    wire [17:0] raw_counter;wire [ADDR_BITS-1:0] formatted;
    wire [4:0] raw_row;
    palim_pvga1a_crtc_counter counter (.pixel_ce(pixel_ce),
        .clk(clk),.reset_n(reset_n),.frame_start(frame_start),.line_end(line_end),
        .scan_line(scan_line),.compare_enable(compare_enable),.word_column(column),.crtc_config(counter_config),
        .pr3(pr3),.cursor_address(cursor_address),.row_end_event(row_end_event),.repeat_line(repeat_line),
        .cursor_start(),.cursor_end(),.cursor_disabled(),.cursor_skew(),.word_address(raw_counter),.row_scan(raw_row),
        .config_supported(counter_supported),.split_active(counter_split),.line_compare_event(counter_compare)
    );
    wire [17:0] paradise_ma;
    palim_pvga1a_memory_address_vce #(.MEMORY_BYTES(MEMORY_BYTES)) format (.pixel_ce(pixel_ce),
        .modified_addr(20'd0),.host_address_supported(1'b0),
        .cpu_address_mode(2'd0),.pr1_high(active_pr1),.gc_memory_map(2'd0),
        .misc_output_bit5(1'b0),.counter_address(raw_counter),
        .row_scan(raw_row),.underline_location(active_underline),.mode_control(active_mode),
        .cpu_supported(),.cpu_ma(),.crtc_supported(format_supported),.crtc_ma(paradise_ma),
        .cpu_bank64(),.crtc_bank64(),.plane_address_bits(),.plane_bytes()
    );
    assign formatted=paradise_ma[ADDR_BITS-1:0];
    assign config_supported=reset_n && counter_supported && format_supported &&
        (frame_start?divider_supported:saved_supported);
    assign counter_address=config_supported?raw_counter:18'b0;
    assign memory_address=config_supported?formatted:{ADDR_BITS{1'b0}};
    // Shared normalized256KiB storage: text/planar use MA; packed DWORD
    // moves the two substituted low pins above the others.
    // Apply row-scan substitutions BEFORE normalization. This is an adapter
    // storage contract, not reconstructed physical Paradise DRAM wiring.
    wire [17:0] linear_word=active_pr1==2 ?
        {1'b0,paradise_ma[16],paradise_ma[0],paradise_ma[15:1]} :
        {paradise_ma[0],paradise_ma[17:1]};
    wire [17:0] linear_dword=active_pr1==2 ?
        {1'b0,paradise_ma[16],paradise_ma[1:0],paradise_ma[15:2]} :
        {paradise_ma[1:0],paradise_ma[17:2]};
    wire [ADDR_BITS-1:0] expanded_address=active_underline[6] ? ADDR_BITS'(linear_dword) :
        !active_mode[6] ? ADDR_BITS'(linear_word) : formatted;
    assign plane_addr=config_supported ? (active_pr1[1] ? expanded_address :
        (active_underline[6] ? ADDR_BITS'({active_pr1[0]?formatted[1:0]:2'b0,formatted[15:2]}) : formatted)) : {ADDR_BITS{1'b0}};
    assign quad_addr={plane_addr[ADDR_BITS-1:2],2'b0};
    assign quad_word=plane_addr[1:0];
    assign row_scan=config_supported?raw_row:5'b0;
    assign split_active=config_supported && !frame_start && counter_split;
    assign line_compare_event=config_supported && counter_compare;
    always @(posedge clk) if(!reset_n || pixel_ce) begin
        if(!reset_n) begin
            saved_supported<=0;saved_underline<=0;saved_mode<=0;saved_pr1<=0;
        end else if(frame_start) begin
            saved_supported<=divider_supported;saved_underline<=underline[6:0];
            saved_mode<=mode;saved_pr1<=pr1_high;
        end
    end
endmodule
