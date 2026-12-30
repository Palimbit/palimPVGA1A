// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// PVGA1A datasheet 19-57: CRT05[6:5] delays the horizontal retrace signal
// by 0..3 character clocks. This optional diagnostic shifts both pulse edges
// without changing raster counters, blanking or Display Enable. Frame-start
// snapshot and rejection of a pulse crossing the line are FPGA test policies,
// not measured internal PVGA1A behavior.
module palim_pvga1a_retrace_delay_single #(
    parameter OPT_IN=0,
    parameter CHARACTER_CYCLES=18
) (
    input wire pixel_ce,
    input wire clk,reset_n,frame_start,enabled,negative_polarity,
    input wire [11:0] x,start_x,end_x,total_width,
    input wire [1:0] delay_chars,
    output wire hsync,config_supported,
    output wire [11:0] origin
);
    wire [11:0] requested_origin=delay_chars*CHARACTER_CYCLES;
    wire requested_valid=(OPT_IN || delay_chars==0) &&
        start_x<end_x && end_x<=total_width &&
        ({1'b0,end_x}+{1'b0,requested_origin})<=total_width;
    reg [11:0] saved_origin=0;
    reg saved_valid=0;
    assign origin=frame_start?requested_origin:saved_origin;
    assign config_supported=reset_n && (frame_start?requested_valid:saved_valid);
    assign hsync=((reset_n && enabled && config_supported &&
        x>=start_x+origin && x<end_x+origin)^negative_polarity);
    always @(posedge clk) if(!reset_n || pixel_ce) begin
        if(!reset_n) begin saved_origin<=0;saved_valid<=0;end
        else if(frame_start) begin
            saved_origin<=requested_origin;
            saved_valid<=requested_valid;
        end
    end
endmodule
