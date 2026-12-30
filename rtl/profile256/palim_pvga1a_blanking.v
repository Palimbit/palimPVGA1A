// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// PVGA1A 19-56/57/58/61: blanking is separate from display enable/retrace.
// Horizontal end compares six bits; vertical end is the eight-bit inclusive
// count: (start - 1) + width. Snapshot at frame_start is this FPGA contract.
// Zero-width encodings, a full-frame blank and display skew are rejected.
// RUNTIME_SHIFT=1 takes the multiple-shift clocking policy from the
// multiple_shift input, for one instance serving text and graphics;
// RUNTIME_SHIFT=0 uses the MULTIPLE_SHIFT parameter and ignores the input.
// Define PALIM_PVGA1A_DSP_MULTIPLIERS to request embedded multipliers for the
// character-width products of this module; undefined leaves the tool default.
`ifdef PALIM_PVGA1A_DSP_MULTIPLIERS
(* multstyle = "dsp" *)
`endif
module palim_pvga1a_blanking #(parameter MULTIPLE_SHIFT=0,parameter RUNTIME_SHIFT=0) (
    input wire multiple_shift,
    input wire pixel_ce,
    input wire clk,reset_n,enabled,frame_start,
    input wire [11:0] x,input wire [10:0] y,next_y,
    input wire [199:0] crtc_config,input wire [5:0] clocking_mode,input wire [3:0] character_dots,
    output wire horizontal_blank,vertical_blank,vertical_blank_next,horizontal_active_wraps,config_supported
);
    wire [7:0] r[0:24];genvar n;
    generate for(n=0;n<25;n=n+1) begin:fields
        assign r[n]=crtc_config[n*8+:8];
    end endgenerate
    wire [8:0] ht={1'b0,r[0]}+9'd5;
    wire [10:0] vt={1'b0,r[7][5],r[7][0],r[6]}+11'd2;
    wire [5:0] hw={r[5][7],r[3][4:0]}-r[2][5:0];
    wire [9:0] vb={r[9][5],r[7][3],r[21]};
    wire [7:0] vw=r[22]+8'd1-r[21];
    wire clock_supported=(RUNTIME_SHIFT?multiple_shift:MULTIPLE_SHIFT)?((clocking_mode & 6'b101010)==0):clocking_mode[5:1]==0;
    wire valid=clock_supported &&
        {1'b0,r[2]}<ht && hw!=0 && {3'b0,hw}<ht &&
        {1'b0,vb}<vt && vw!=0 && {3'b0,vw}<vt;
    wire [11:0] new_ht=ht*character_dots;
    wire [11:0] new_hs=r[2]*character_dots;
    wire [11:0] new_hw=hw*character_dots;
    wire [11:0] new_he=new_hs+new_hw;
    wire new_hwrap=new_he>new_ht;
    wire [11:0] new_hend=new_hwrap?new_he-new_ht:new_he;
    wire [10:0] new_ve={1'b0,vb}+{3'b0,vw};
    wire new_vwrap=new_ve>vt;
    wire [10:0] new_vend=new_vwrap?new_ve-vt:new_ve;
    reg supported=0;
    reg [11:0] h_start=0,h_end=0;
    reg [10:0] v_start=0,v_end=0;
    reg h_wrap=0,v_wrap=0,active_wraps=0;
    // Normalize the wrapped interval at the snapshot edge, so no stored totals
    // or repeated live subtractions are needed and no cycle is added.
    wire [11:0] active_hs=frame_start?new_hs:h_start;
    wire [11:0] active_he=frame_start?new_hend:h_end;
    wire [10:0] active_vs=frame_start?{1'b0,vb}:v_start;
    wire [10:0] active_ve=frame_start?new_vend:v_end;
    wire active_hw=frame_start?new_hwrap:h_wrap;
    wire active_vw=frame_start?new_vwrap:v_wrap;
    assign config_supported=reset_n && (frame_start?valid:supported);
    wire hb=active_hw?(x>=active_hs || x<active_he):(x>=active_hs && x<active_he);
    wire vb_interval=active_vw?(y>=active_vs || y<active_ve):(y>=active_vs && y<active_ve);
    assign horizontal_blank=enabled && (!config_supported || hb);
    assign vertical_blank=enabled && (!config_supported || vb_interval);
    wire next_vb_interval=active_vw?(next_y>=active_vs || next_y<active_ve):(next_y>=active_vs && next_y<active_ve);
    assign vertical_blank_next=enabled && (!config_supported || next_vb_interval);
    assign horizontal_active_wraps=frame_start?(new_he<new_ht):active_wraps;
    always @(posedge clk) if(!reset_n || pixel_ce) begin
        if(!reset_n) begin
            supported<=0;h_start<=0;h_end<=0;v_start<=0;v_end<=0;h_wrap<=0;v_wrap<=0;active_wraps<=0;
        end else if(frame_start) begin
            supported<=valid;h_start<=new_hs;h_end<=new_hend;h_wrap<=new_hwrap;active_wraps<=new_he<new_ht;
            v_start<={1'b0,vb};v_end<=new_vend;v_wrap<=new_vwrap;
        end
    end
endmodule
