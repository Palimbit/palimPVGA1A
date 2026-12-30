// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Text consumer: 40/80 columns, 7/8/9/10 dots, up to 32 glyph scans, with the
// row caches of palim_pvga1a_text_rows and the planner of palim_pvga1a_text_plan.
// Two row caches hold character, attribute and glyph snapshots. Not chip fetch timing.
// SHARED_RASTER=1 takes timing, blanking, scaler window and display skew
// from the 73-bit shared_raster input (palim_pvga1a_raster) instead of
// this engine's own generators, whose outputs are then unused and removed
// by synthesis. raster_active_line and raster_dots are what the raster needs back.
// half_glyph_scan (honoured only with SHARED_RASTER) renders one display line
// per pair of glyph scans from the full cached font, for a half-height raster.
// REGISTERED_POSITION=1 registers out_x/out_y with the cache/dot stage, like
// DE, border and sync; the default 0 exports the live raster counters.
// PRIME_BOTH_ROW_BANKS=1 reports ready after both row banks are filled; the
// default 0 reports it after the first.
// SPLIT_ROW_CACHE=1 stores glyph quads (2048x32) and per-cell metadata
// (256x20) in two power-of-two memories instead of one 1296x52 memory.
// ROW_CACHE_RAM_STYLE is the ramstyle of whichever form is built.
// Define PALIM_PVGA1A_DSP_MULTIPLIERS to request embedded multipliers for the
// character-width products of this module; undefined leaves the tool default.
// PR1_ADDRESSING_ONLY=1: PR1[7:6] programs the chip address tables and does
// not describe the installed DRAM (PVGA1A 19-86: 256 KiB uses 64Kx4 devices
// with MA8 unused). All PR1 organizations are decoded; the 16-bit plane
// address aliases the unconnected upper bits. The default 0 rejects PR1=1x.
// COMPACT_DISPLAY=1 gives the blink counters the width of their ratios.
`ifdef PALIM_PVGA1A_DSP_MULTIPLIERS
(* multstyle = "dsp" *)
`endif
module palim_pvga1a_text_engine #(parameter CURSOR_HALF_FRAMES=8,CHARACTER_HALF_FRAMES=16,parameter SHARED_RASTER=0,parameter REGISTERED_POSITION=0,parameter PRIME_BOTH_ROW_BANKS=0,parameter SPLIT_ROW_CACHE=0,parameter ROW_CACHE_RAM_STYLE="M10K",parameter PR1_ADDRESSING_ONLY=0,
  parameter COMPACT_DISPLAY=0) (
    input wire [72:0] shared_raster,input wire half_glyph_scan,output wire raster_active_line,output wire [3:0] raster_dots,
    input wire pixel_ce,
    input wire clk,reset_n,run,load_config,
    input wire [199:0] crtc_config,input wire [7:0] miscellaneous_output,
    input wire [5:0] clocking_mode,input wire [15:0] font_a_offset,font_b_offset,
    input wire text_supported,blink_enabled,line_graphics_enabled,panning_compatibility,
    input wire [3:0] horizontal_panning,input wire [7:0] pr1,pr2,pr3,
    output wire ready,configured,fault,
    output wire video_valid,video_reserved,output wire [15:0] video_addr,
    input wire video_ready,video_rsp_valid,input wire [127:0] video_rsp_rdata,
    output wire [3:0] color_index,output wire [11:0] out_x,output wire [10:0] out_y,
    output reg out_visible=0,out_hs=1,out_vs=1,window_visible=0,out_border=0
);
    wire [11:0] x;wire [10:0] y,physical_y;wire physical_line_odd;
    wire [11:0] own_x,own_source_x,own_origin;wire [10:0] own_y,own_physical_y;
    wire own_line_odd,own_visible,own_hs,own_vs,own_frame_start,own_timing_ok,own_hblank,own_vblank,own_vblank_next,own_wrap,own_blank_ok;
    wire own_scaler_visible,own_scaler_padding,own_display_visible,own_display_ok;
    wire [8:0] columns={1'b0,crtc_config[8+:8]}+9'd1;
    wire [3:0] dots;wire vga_text_controls_ok;
    palim_pvga1a_text_controls controls(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.cnf3(1'b1),.pr2(pr2),
      .miscellaneous_output(miscellaneous_output),.attribute(8'd0),.clocking_mode(clocking_mode),
      .character_dots(dots),.font_plane3(),.special_underline(),.vga_supported(vga_text_controls_ok),
      .hsync_clock_16_18(),.external_clock_bit(),.internal_clock_select());
    wire [11:0] total_x=({1'b0,crtc_config[0+:8]}+12'd5)*dots;
    wire [9:0] logical_height={crtc_config[7*8+6],crtc_config[7*8+1],crtc_config[18*8+:8]}+10'd1;
    wire vertical_divide=crtc_config[23*8+2];
    wire [10:0] requested_height=vertical_divide?{logical_height,1'b0}:{1'b0,logical_height};
    wire [9:0] height=requested_height[9:0];
    wire [11:0] width=columns*dots;
    wire character_on,cursor_on,visible,hs,vs,frame_start,timing_supported,address_supported,scan_fault;
    wire display_visible,display_ok;wire [11:0] source_x,display_origin;
    palim_pvga1a_display_skew display_shift(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.frame_start(frame_start),
      .active_line(run && timing_supported && physical_y<requested_height),.x(x),.base_width(width),
      .total_width(total_x),.skew(crtc_config[3*8+5+:2]),.character_dots(dots),
      .source_x(own_source_x),.origin(own_origin),.visible(own_display_visible),.config_supported(own_display_ok));
    wire [9:0] vsync_line={crtc_config[7*8+7],crtc_config[7*8+2],crtc_config[16*8+:8]};
    wire [9:0] compare_line={crtc_config[9*8+6],crtc_config[7*8+4],crtc_config[24*8+:8]};
    reg pan_disabled=0;
    wire [3:0] pan_value;
    // A shift of a whole cell or more has no meaning: no shift.
    wire [3:0] pan_shift=pan_value<dots?pan_value:4'd0;
    // REGISTERED_POSITION: coordinates follow the cache/dot stage, so a later
    // palette output register sees metadata for the same pixel.
    reg [11:0] staged_x=0;reg [10:0] staged_y=0;
    assign out_x=REGISTERED_POSITION?staged_x:x;assign out_y=REGISTERED_POSITION?staged_y:physical_y;
    palim_pvga1a_text_panning pan(.pixel_ce(pixel_ce),.nine_dot(!clocking_mode[0]),.horizontal_panning(pan_disabled?(clocking_mode[0]?4'd0:4'd8):horizontal_panning),.shift(pan_value),.config_supported());
    always @(posedge clk) if(!reset_n || pixel_ce)begin
      if(!reset_n)pan_disabled<=0;
      else if(x==0 && y==vsync_line && !physical_line_odd)pan_disabled<=0;
      else if(panning_compatibility && x==total_x-1 && y==compare_line && (!vertical_divide || physical_line_odd))pan_disabled<=1;
    end
    reg plan_started=0,primed=0,schedule_fault=0;reg [1:0] row_ready=0;
    reg [3:0] out_dot=0;reg [4:0] out_scan=0;
    wire plan_valid,plan_ready,plan_fault;
    wire hblank,vblank,vblank_next,horizontal_wrap,blanking_supported;
    wire [10:0] total_y={1'b0,crtc_config[7*8+5],crtc_config[7*8],crtc_config[6*8+:8]}+11'd2;
    wire [10:0] next_y=vertical_divide && !physical_line_odd?y:(y==total_y-1?11'd0:y+11'd1);
    wire scaler_visible,scaler_padding;
    palim_pvga1a_scaler_window scaler_window(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.enabled(run && timing_supported),
        .horizontal_blank(hblank),.vertical_blank(vblank),.vertical_blank_next(vblank_next),.wraps(horizontal_wrap),.visible(own_scaler_visible),.padding(own_scaler_padding));
    assign ready=primed && timing_supported && address_supported && text_supported;
    assign configured=run && ready && blanking_supported && display_ok;
    assign fault=scan_fault;
    palim_pvga1a_blanking blanking(.multiple_shift(1'b0),.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.enabled(run && timing_supported),
        .frame_start(frame_start),.x(x),.y(y),.next_y(next_y),.crtc_config(crtc_config),.clocking_mode(clocking_mode),.character_dots(dots),
        .horizontal_blank(own_hblank),.vertical_blank(own_vblank),.vertical_blank_next(own_vblank_next),.horizontal_active_wraps(own_wrap),.config_supported(own_blank_ok));
    palim_pvga1a_timing timing(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.run(run),.load_config(load_config),
        .crtc_config(crtc_config),.miscellaneous_output(miscellaneous_output),.clocking_mode(clocking_mode),.character_dots(dots),
        .config_supported(own_timing_ok),.x(own_x),.y(own_y),.visible(own_visible),.hsync(own_hs),.vsync(own_vs),.frame_start(own_frame_start),.physical_y(own_physical_y),.physical_line_odd(own_line_odd));
    assign address_supported=!plan_fault && vga_text_controls_ok && !(dots==10 && line_graphics_enabled) && columns<=80 && columns!=0 && height!=0 && !requested_height[10] &&
        ({1'b0,columns}+{8'b0,crtc_config[3*8+5+:2]})<=({2'b0,crtc_config[0+:8]}+10'd5) &&
        crtc_config[20*8+5+:2]==0 && (crtc_config[23*8+:4] & 4'b1011)==3 && (PR1_ADDRESSING_ONLY!=0 || !pr1[7]);
    palim_pvga1a_text_phase #(.CURSOR_HALF_FRAMES(CURSOR_HALF_FRAMES),.CHARACTER_HALF_FRAMES(CHARACTER_HALF_FRAMES),
        .COUNT_BITS(COMPACT_DISPLAY?$clog2(CURSOR_HALF_FRAMES>CHARACTER_HALF_FRAMES?CURSOR_HALF_FRAMES:CHARACTER_HALF_FRAMES):32)) phases(.pixel_ce(pixel_ce),
        .clk(clk),.reset_n(reset_n),.retrace_start(run && timing_supported && x==0 && y==vsync_line && !physical_line_odd),
        .cursor_on(cursor_on),.character_on(character_on));
    wire plan_start=load_config && !plan_started || run && x==0 && physical_y==height+1;
    wire [17:0] plan_counter;wire [4:0] plan_maximum;wire plan_double;wire [1:0] plan_pr1;wire [9:0] plan_begin,plan_end;wire [4:0] plan_scan;wire [7:0] plan_mode;
    palim_pvga1a_text_plan #(.PR1_ADDRESSING_ONLY(PR1_ADDRESSING_ONLY)) planner(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.begin_frame(plan_start),.crtc_config(crtc_config),
        .display_height(height),.pr1_high(pr1[7:6]),.pr3(pr3),.maximum_scan(plan_maximum),.double_scan(plan_double),.descriptor_pr1(plan_pr1),.descriptor_valid(plan_valid),.descriptor_ready(plan_ready),.counter_base(plan_counter),
        .begin_line(plan_begin),.end_line(plan_end),.first_scan(plan_scan),.mode_control(plan_mode),.finished(),.fault(plan_fault));
    reg next_bank=0,active_bank=0;reg [9:0] bank_begin[0:1],bank_end[0:1];
    reg [4:0] bank_scan[0:1];reg [17:0] bank_counter[0:1];reg bank_double[0:1];
    wire fill_ready,cache_done,cache_done_bank,cache_fault;
    wire fill_valid=reset_n && (run || !primed) && !schedule_fault && !plan_start && plan_valid && !row_ready[next_bank] && fill_ready;
    assign plan_ready=fill_valid;
    wire switch_row=run && x==0 && physical_y<height && physical_y!=0 && physical_y==bank_end[active_bank];
    wire render_bank=physical_y==0?1'b0:(switch_row?!active_bank:active_bank);
    wire [9:0] relative_line=physical_y[9:0]-bank_begin[render_bank];
    wire [4:0] render_scan=bank_scan[render_bank]+(bank_double[render_bank]?relative_line[5:1]:relative_line[4:0]);
    reg [3:0] raster_dot=0;reg [6:0] raster_column=0;
    always @(posedge clk) if(!reset_n || pixel_ce)begin
        if(!reset_n || !run || x==total_x-1)begin raster_dot<=pan_shift;raster_column<=0;end
        else if(x==display_origin)begin raster_dot<=pan_shift==dots-1?0:pan_shift+1'b1;raster_column<=pan_shift==dots-1?1:0;end
        else if(display_visible && raster_dot==dots-1)begin raster_dot<=0;raster_column<=raster_column+1'b1;end
        else if(display_visible)raster_dot<=raster_dot+1'b1;
    end
    // Half-height text keeps the full font cached; the half-height row
    // descriptor addresses each pair of scans.
    wire half_glyph=SHARED_RASTER && half_glyph_scan;
    wire [4:0] font_scan=half_glyph?{render_scan[3:0],1'b0}:render_scan;
    wire [4:0] font_maximum=half_glyph?{plan_maximum[3:0],1'b1}:plan_maximum;
    wire [17:0] render_counter=bank_counter[render_bank]+{11'b0,raster_column};
    wire [51:0] cache_data;
    palim_pvga1a_text_rows #(.PR1_ADDRESSING_ONLY(PR1_ADDRESSING_ONLY),.SPLIT_ROW_CACHE(SPLIT_ROW_CACHE),.ROW_CACHE_RAM_STYLE(ROW_CACHE_RAM_STYLE)) rows(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.fill_valid(fill_valid),.fill_bank(next_bank),
        .columns(7'(columns+1)),.fill_counter_base(plan_counter),.fill_maximum(font_maximum),.fill_pr2(pr2),.fill_pr1(plan_pr1),.fill_mode(plan_mode),.font_a_block(font_a_offset[15:13]),.font_b_block(font_b_offset[15:13]),
        .fill_ready(fill_ready),.done(cache_done),.done_bank(cache_done_bank),.fault(cache_fault),
        .video_valid(video_valid),.video_reserved(video_reserved),.video_addr(video_addr),.video_ready(video_ready),
        .video_rsp_valid(video_rsp_valid),.video_rsp_rdata(video_rsp_rdata),
        .render_bank(render_bank),.render_column(display_visible?raster_column:7'd0),.render_scan(font_scan),.render_data(cache_data));
    integer bank_number;
    always @(posedge clk) if(!reset_n || pixel_ce)begin
        if(!reset_n)begin
            plan_started<=0;primed<=0;schedule_fault<=0;row_ready<=0;next_bank<=0;active_bank<=0;
            for(bank_number=0;bank_number<2;bank_number=bank_number+1)begin bank_begin[bank_number]<=0;bank_end[bank_number]<=0;bank_scan[bank_number]<=0;bank_counter[bank_number]<=0;bank_double[bank_number]<=0;end
        end else begin
            if(plan_start)begin plan_started<=1;row_ready<=0;next_bank<=0;end
            if(fill_valid)begin
                bank_begin[next_bank]<=plan_begin;bank_end[next_bank]<=plan_end;
                bank_scan[next_bank]<=plan_scan;bank_double[next_bank]<=plan_double;bank_counter[next_bank]<=plan_counter;next_bank<=!next_bank;
            end
            // PRIME_BOTH_ROW_BANKS waits for bank 1, filled after bank 0.
            if(cache_done)begin row_ready[cache_done_bank]<=1;if(!run && cache_done_bank==(PRIME_BOTH_ROW_BANKS?1'b1:1'b0))primed<=1;end
            if(run && x==0 && physical_y==0)begin active_bank<=0;if(!row_ready[0] || bank_begin[0]!=0)schedule_fault<=1;end
            if(switch_row)begin
                if(!row_ready[!active_bank] || bank_begin[!active_bank]!=physical_y)schedule_fault<=1;
                active_bank<=!active_bank;row_ready[active_bank]<=0;
            end
            if(run && x==0 && physical_y==height)row_ready<=0;
        end
    end
    assign scan_fault=plan_fault || cache_fault || schedule_fault;
    reg out_cursor_match=0;
    always @(posedge clk) if(!reset_n || pixel_ce)begin
        if(!reset_n)begin staged_x<=0;staged_y<=0;out_visible<=0;out_border<=0;window_visible<=0;out_hs<=1;out_vs<=1;out_dot<=0;out_scan<=0;out_cursor_match<=0;end
        else begin
            // Match the single cache/dot stage; video_window adds a further output register.
            staged_x<=x;staged_y<=physical_y;window_visible<=scaler_visible;
            out_border<=scaler_visible && (!display_visible || scaler_padding);
            out_visible<=display_visible && configured;out_hs<=hs;out_vs<=vs;out_dot<=(x==display_origin?pan_shift:raster_dot);out_scan<=font_scan;
            out_cursor_match<=render_counter==({pr3[4:3],crtc_config[14*8+:8],crtc_config[15*8+:8]}+{16'b0,crtc_config[11*8+5+:2]});
        end
    end
    wire [15:0] glyph_pair=out_scan[1]?cache_data[31:16]:cache_data[15:0];
    // Half-height text shows both scans of the pair on one line; otherwise one byte.
    wire [7:0] glyph=(glyph_pair[7:0] & {8{!out_scan[0]}}) |
                     (glyph_pair[15:8] & {8{out_scan[0] || half_glyph}});
    wire [5:0] cursor_start,cursor_end;
    palim_pvga1a_scan_values cursor_values(.pixel_ce(pixel_ce),.crtc_config(crtc_config),.pr3(pr3),
      .preset(),.maximum(),.cursor_start(cursor_start),.cursor_end(cursor_end),.double_scan(),.cursor_disabled(),.cursor_skew());
    palim_pvga1a_text_pixel effects(.pixel_ce(pixel_ce),.glyph(glyph),.character(cache_data[51:44]),
      .attribute(cache_data[39:32]),.foreground(cache_data[43:40]),.dot(out_dot),.character_dots(dots),
      .row(out_scan),.combine_rows(half_glyph),.underline_row(crtc_config[20*8+:5]),.cursor_start(cursor_start),.cursor_end(cursor_end),
      .cursor_disabled(crtc_config[10*8+5]),.cursor_match(out_cursor_match),.cursor_on(cursor_on),
      .character_on(character_on),.blink_enabled(blink_enabled),.line_graphics(line_graphics_enabled),
      .special_underline(pr2[2]),.color_index(color_index),.cursor_visible(),.config_supported());
    // Raster selection. The default uses this engine's own generators exactly.
    assign raster_dots=dots;
    assign raster_active_line=run && timing_supported && physical_y<requested_height;
    assign {x,y,physical_y,physical_line_odd,visible,hs,vs,frame_start,timing_supported,hblank,vblank,vblank_next,horizontal_wrap,blanking_supported,scaler_visible,scaler_padding,source_x,display_origin,display_visible,display_ok}=
        SHARED_RASTER?shared_raster:{own_x,own_y,own_physical_y,own_line_odd,own_visible,own_hs,own_vs,own_frame_start,own_timing_ok,own_hblank,own_vblank,own_vblank_next,own_wrap,own_blank_ok,own_scaler_visible,own_scaler_padding,own_source_x,own_origin,own_display_visible,own_display_ok};
endmodule
