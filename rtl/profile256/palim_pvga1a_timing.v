// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Raster timing advanced by the pixel enable.
// Wrapped retrace intervals are compared on the reset character/line counters.
// Independent physical row and vertical timing clocks follow the
// combined-clock consumer. Display skew and blanking remain separate.
// Define PALIM_PVGA1A_DSP_MULTIPLIERS to request embedded multipliers for the
// character-width products of this module; undefined leaves the tool default.
`ifdef PALIM_PVGA1A_DSP_MULTIPLIERS
(* multstyle = "dsp" *)
`endif
module palim_pvga1a_timing (
    input wire pixel_ce,
    input wire clk,reset_n,run,load_config,
    input wire [199:0] crtc_config,
    input wire [7:0] miscellaneous_output,
    input wire [5:0] clocking_mode,input wire [3:0] character_dots,
    output reg config_supported=0,
    output reg [11:0] x=0,
    output reg [10:0] y=0,
    output wire visible,hsync,vsync,frame_start,
    output wire [10:0] physical_y,output wire physical_line_odd
);
    wire [7:0] r[0:24];
    genvar n;
    generate for(n=0;n<25;n=n+1) begin: fields
        assign r[n]=crtc_config[n*8+:8];
    end endgenerate
    wire [8:0] ht={1'b0,r[0]}+9'd5;
    wire [8:0] hd={1'b0,r[1]}+9'd1;
    wire [4:0] hw=r[5][4:0]-r[4][4:0];
    wire [8:0] he={1'b0,r[4]}+{4'b0,hw};
    // Horizontal retrace (19-57): it starts at character count CRT04 and ends
    // where the count matches CRT05[4:0]; when that is past the total, the end
    // falls on the next line. CRT05[6:5] delays the signal by 0-3 character
    // clocks, both edges; an edge delayed past the total falls on the next line.
    wire [1:0] hdelay=r[5][6:5];
    wire [8:0] raw_end=he>ht?{4'b0,r[5][4:0]}:he;
    wire [9:0] delayed_start={2'b0,r[4]}+{8'b0,hdelay};
    wire [9:0] delayed_end={1'b0,raw_end}+{8'b0,hdelay};
    wire [9:0] wrapped_start=delayed_start>={1'b0,ht}?delayed_start-{1'b0,ht}:delayed_start;
    wire [9:0] wrapped_end=delayed_end>={1'b0,ht}?delayed_end-{1'b0,ht}:delayed_end;
    wire [10:0] vt={1'b0,r[7][5],r[7][0],r[6]}+11'd2;
    wire [10:0] vd={1'b0,r[7][6],r[7][1],r[18]}+11'd1;
    wire [9:0] vs={r[7][7],r[7][2],r[16]};
    wire [3:0] vw=r[17][3:0]-vs[3:0];
    wire [10:0] ve={1'b0,vs}+{7'b0,vw};
    wire valid_profile=(character_dots>=7 && character_dots<=10) && !clocking_mode[3] && !clocking_mode[5] &&
        r[23][7] &&
        (hdelay==0 || ({1'b0,r[4]}<ht && raw_end<=ht && wrapped_start!=wrapped_end)) &&
        hd+{7'b0,r[3][6:5]}<=ht &&
        hd<ht && {1'b0,r[4]}>=hd && hw!=0 &&
        vd<vt && {1'b0,vs}>=vd && vw!=0;
    reg [11:0] h_total=0,h_display=0,h_start=0,h_end=0;
    reg [10:0] v_total=0,v_display=0,v_start=0,v_end=0;
    reg h_negative=1,v_negative=1,h_wrap=0,v_wrap=0;
    reg v_divide=0,line_odd=0;
    wire active=reset_n && run && config_supported && !load_config;
    assign visible=active && x<h_display && y<v_display;
    assign hsync=((active && (h_wrap?(x>=h_start || x<h_end):(x>=h_start && x<h_end)))^h_negative);
    assign vsync=((active && (v_wrap?(y>=v_start || y<v_end):(y>=v_start && y<v_end)))^v_negative);
    assign frame_start=active && x==0 && y==0 && !line_odd;
    assign physical_line_odd=line_odd;
    assign physical_y=v_divide?{y[9:0],line_odd}:y;
    always @(posedge clk) if(!reset_n || pixel_ce) begin
        if(!reset_n) begin
            config_supported<=0;x<=0;y<=0;v_divide<=0;line_odd<=0;
            h_total<=0;h_display<=0;h_start<=0;h_end<=0;
            v_total<=0;v_display<=0;v_start<=0;v_end<=0;
            h_negative<=1;v_negative<=1;h_wrap<=0;v_wrap<=0;
        end else begin
            if(load_config) begin
                config_supported<=valid_profile;
                v_divide<=r[23][2];line_odd<=0;
                h_total<=ht*character_dots;
                h_display<=hd*character_dots;
                if(hdelay==0)begin
                    h_start<=r[4]*character_dots;
                    h_wrap<=he>ht;h_end<=raw_end*character_dots;
                end else begin
                    h_start<=12'(wrapped_start)*12'(character_dots);
                    h_wrap<=wrapped_end<wrapped_start;h_end<=12'(wrapped_end)*12'(character_dots);
                end
                v_total<=vt;v_display<=vd;v_start<={1'b0,vs};v_wrap<=ve>vt;v_end<=ve>vt?{7'b0,r[17][3:0]}:ve;
                h_negative<=miscellaneous_output[6];v_negative<=miscellaneous_output[7];
            end
            if(!active) begin x<=0;y<=0;line_odd<=0;end
            else if(x==h_total-12'd1) begin
                x<=0;
                if(v_divide && !line_odd)line_odd<=1;
                else begin
                    line_odd<=0;
                    if(y==v_total-11'd1)y<=0;else y<=y+11'd1;
                end
            end else x<=x+12'd1;
        end
    end
endmodule
