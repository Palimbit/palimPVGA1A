// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// PVGA1A datasheet 19-56: CRT03[6:5] delays Display Enable by 0..3
// character clocks relative to sync. This independent consumer snapshots
// skew at frame start; memory scanning uses source_x, while sync and blanking
// remain in the unshifted raster. Extending DE into blanking is clipped by
// the blanking consumer. Snapshot timing is an FPGA policy.
module palim_pvga1a_display_skew_single #(
    parameter OPT_IN=0,
    parameter CHARACTER_CYCLES=18
) (
    input wire pixel_ce,
    input wire clk,reset_n,frame_start,active_line,
    input wire [11:0] x,base_width,total_width,
    input wire [1:0] skew,
    output wire [11:0] source_x,
    output wire visible,config_supported,
    output wire [11:0] origin
);
    wire [11:0] requested_origin=skew*CHARACTER_CYCLES;
    wire requested_valid=(OPT_IN || skew==0) && base_width!=0 &&
        total_width!=0 && ({1'b0,base_width}+{1'b0,requested_origin})<=total_width;
    reg [11:0] saved_origin=0;
    reg saved_valid=0;
    assign origin=frame_start?requested_origin:saved_origin;
    assign config_supported=reset_n && (frame_start?requested_valid:saved_valid);
    assign source_x=x-origin;
    assign visible=config_supported && active_line &&
        x>=origin && x<origin+base_width;
    always @(posedge clk) if(!reset_n || pixel_ce) begin
        if(!reset_n) begin saved_origin<=0;saved_valid<=0;end
        else if(frame_start) begin
            saved_origin<=requested_origin;
            saved_valid<=requested_valid;
        end
    end
endmodule
