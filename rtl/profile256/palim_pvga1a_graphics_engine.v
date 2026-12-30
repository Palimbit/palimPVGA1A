// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Connects the planar, CGA, 256-colour and full-rate pixel formatters to VRAM.
// Address normalization follows the project's shared four-plane storage layout.
// This is a display adapter, not a claim of complete PVGA1A internal timing.
// SHARED_RASTER=1 takes timing, blanking, scaler window and display skew
// from the 73-bit shared_raster input (palim_pvga1a_raster) instead of
// this engine's own generators, whose outputs are then unused and removed
// by synthesis. raster_active_line is the request the raster needs back.
// COMPACT_DISPLAY=1 keeps the fetched quads and the window delays in block
// RAM (palim_pvga1a_graphics_scanout_ram); video_rsp_stored then comes from
// palim_pvga1a_video_transport. The quad scanout and the two window delays
// stay in the source with their reset held and no load, and synthesis
// removes them. The default 0 ignores video_rsp_stored.
module palim_pvga1a_graphics_engine #(parameter SHARED_RASTER=0,parameter WINDOW_RAM_DELAY=0,parameter WINDOW_RAM_STYLE="M9K",parameter PR1_ADDRESSING_ONLY=0,
  parameter COMPACT_DISPLAY=0) (
    input wire video_rsp_stored,
    input wire [72:0] shared_raster,output wire raster_active_line,
    input wire pixel_ce,
 input wire clk,reset_n,run,load_config,
 input wire [199:0] crtc_config,input wire [7:0] miscellaneous_output,
 input wire [5:0] clocking_mode,input wire [6:0] graphics_mode,
 input wire [1:0] pr1_high,input wire [7:0] pr3,input wire [3:0] horizontal_panning,
 input wire graphics_supported,panning_compatibility,full_rate,sparse_words,
 output wire ready,configured,fault,
 output wire video_valid,video_reserved,output wire [15:0] video_addr,
 input wire video_ready,video_rsp_valid,input wire [127:0] video_rsp_rdata,
 output wire [3:0] color_index,output wire [7:0] packed_index,output wire pixel_half,
 output wire out_visible,out_hs,out_vs,window_visible,out_border,
 output wire [11:0] out_x,output wire [10:0] out_y
);
 wire [11:0] x;wire [10:0] y,physical_y;wire physical_line_odd;wire visible,hs,vs,frame_start;
 wire timing_ok,address_ok,blank_ok,hblank,vblank,vblank_next,horizontal_wrap,split_active,compare_event;
 wire [10:0] total_y={1'b0,crtc_config[7*8+5],crtc_config[7*8],crtc_config[6*8+:8]}+11'd2;
 wire [10:0] next_y=crtc_config[23*8+2] && !physical_line_odd?y:(y==total_y-1?11'd0:y+11'd1);
 wire [15:0] fetch_group,plane_address;
 wire [11:0] own_x,own_source_x,own_origin;wire [10:0] own_y,own_physical_y;
 wire own_line_odd,own_visible,own_hs,own_vs,own_frame_start,own_timing_ok,own_hblank,own_vblank,own_vblank_next,own_wrap,own_blank_ok;
 wire own_scaler_visible,own_scaler_padding,own_display_visible,own_display_ok;
 wire [11:0] total_x=({1'b0,crtc_config[0+:8]}+12'd5)*8;
 wire [11:0] width=({1'b0,crtc_config[8+:8]}+12'd1)*8;
 wire [9:0] height={crtc_config[7*8+6],crtc_config[7*8+1],crtc_config[18*8+:8]}+10'd1;
 wire [9:0] vsync_line={crtc_config[7*8+7],crtc_config[7*8+2],crtc_config[16*8+:8]};
 palim_pvga1a_timing timing(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.run(run),.load_config(load_config),
  .crtc_config(crtc_config),.miscellaneous_output(miscellaneous_output),.clocking_mode(clocking_mode),.character_dots(4'd8),
  .config_supported(own_timing_ok),.x(own_x),.y(own_y),.visible(own_visible),.hsync(own_hs),.vsync(own_vs),.frame_start(own_frame_start),.physical_y(own_physical_y),.physical_line_odd(own_line_odd));
 palim_pvga1a_blanking #(.MULTIPLE_SHIFT(1)) blanking(.multiple_shift(1'b0),.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.enabled(run && timing_ok),
  .frame_start(frame_start),.x(x),.y(y),.next_y(next_y),.crtc_config(crtc_config),.clocking_mode(clocking_mode),.character_dots(4'd8),
  .horizontal_blank(own_hblank),.vertical_blank(own_vblank),.vertical_blank_next(own_vblank_next),.horizontal_active_wraps(own_wrap),.config_supported(own_blank_ok));
 palim_pvga1a_display_address #(.BYTE_PANNING(1),.PR1_ADDRESSING_ONLY(PR1_ADDRESSING_ONLY)) addresses(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),
  .frame_start(frame_start),.line_end(run && timing_ok && x==total_x-1),.scan_line(y[9:0]),.compare_enable(!crtc_config[23*8+2] || physical_line_odd),
  .character_column({fetch_group[13:0],2'b0}),.crtc_config(crtc_config),.pr1_high(pr1_high),.pr3(pr3),.cursor_address(),.row_end_event(),.repeat_line(),
  .counter_address(),.memory_address(),.plane_addr(plane_address),.quad_addr(),.quad_word(),.row_scan(),
  .config_supported(address_ok),.split_active(split_active),.line_compare_event(compare_event));
 reg pan_disabled=0;
 always @(posedge clk) if(!reset_n || pixel_ce)begin
  if(!reset_n || x==0 && y==vsync_line && !physical_line_odd)pan_disabled<=0;
  else if(compare_event && panning_compatibility)pan_disabled<=1;
 end
 // Odd/even host storage keeps one logical word at each even plane address.
 // The gather adapter restores contiguous serializer words from that layout.
 wire [15:0] logical_address=sparse_words?{1'b0,plane_address[15:1]}:plane_address;
 wire [15:0] panned_address=logical_address+{14'b0,crtc_config[8*8+5+:2]};
 // AC13 (19-75/76): 0-7 dots; with 256 colours 0, 2, 4 and 6 are 0-3 pixels,
 // of two dots, or of one at the full rate. The other values are not in the
 // table: bit 3, and bit 0 with 256 colours, are left out.
 wire [2:0] fine_pan=pan_disabled?3'd0:{horizontal_panning[2:1],horizontal_panning[0] && !graphics_mode[6]};
 wire [4:0] initial_shift=full_rate?{1'b0,panned_address[1:0],fine_pan[2:1]}:
  {panned_address[1:0],3'b0}+{2'b0,fine_pan};
 wire [6:0] groups=full_rate?7'((width+{7'b0,initial_shift}+15)>>4):
  7'((width+{7'b0,initial_shift}+31)>>5);
 wire [10:0] physical_height=crtc_config[23*8+2]?{height,1'b0}:{1'b0,height};
 wire display_visible,display_ok;wire [11:0] display_source_x,display_origin;
 palim_pvga1a_display_skew display_shift(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.frame_start(frame_start),
  .active_line(run && timing_ok && y<height),.x(x),.base_width(width),.total_width(total_x),
  .skew(crtc_config[3*8+5+:2]),.character_dots(4'd8),.source_x(own_source_x),
  .origin(own_origin),.visible(own_display_visible),.config_supported(own_display_ok));
 wire line_start=run && timing_ok && y<height && x==display_origin;
 reg [4:0] dot=0,saved_shift=0;reg [6:0] saved_groups=0;
 wire [4:0] active_shift=line_start?initial_shift:saved_shift;
 // The raster and the fetch of a line use one count from beginning to end,
 // whatever is written to AC13 or CRT08 meanwhile.
 wire [6:0] active_groups=line_start?groups:saved_groups;
 wire source_visible=run && timing_ok && y<height &&
  x>=display_origin && display_source_x<(full_rate?{active_groups,4'b0}:{active_groups,5'b0})-active_shift;
 wire [4:0] dot_index=line_start?initial_shift:dot;
 wire group_start=source_visible && (line_start || dot==0);
 always @(posedge clk) if(!reset_n || pixel_ce)begin
  if(!reset_n)begin dot<=0;saved_shift<=0;saved_groups<=0;end
  else if(line_start)begin
   dot<=full_rate?{1'b0,initial_shift[3:0]+4'd1}:initial_shift+5'd1;
   saved_shift<=initial_shift;saved_groups<=groups;
  end else dot<=full_rate?{1'b0,dot[3:0]+4'd1}:dot+5'd1;
 end
 wire plain_window,paired_window,plain_border,paired_border;
 wire scaler_visible,scaler_padding;
 wire quad_reset_n=reset_n && COMPACT_DISPLAY==0;
 wire quad_valid,quad_reserved,quad_visible,quad_hs,quad_vs,quad_half,quad_fault;
 wire [15:0] quad_addr,quad_group;wire [3:0] quad_color;wire [7:0] quad_packed;
 palim_pvga1a_graphics_scanout scanout(.pixel_ce(pixel_ce),.clk(clk),.reset_n(quad_reset_n),.visible(source_visible),
  .hsync(hs),.vsync(vs),.line_start(line_start),.group_start(group_start),.stop(!run),
  .clocking_mode(clocking_mode),.graphics_mode(graphics_mode),.groups(active_groups),.full_rate(full_rate),
  .serializer_load(),.serializer_chars(),.dot_index(dot_index),.group_addr({panned_address[15:2],2'b0}),
  .fetch_group(quad_group),.video_valid(quad_valid),.video_reserved(quad_reserved),.video_addr(quad_addr),
  .video_ready(video_ready),.video_rsp_valid(video_rsp_valid),.video_rsp_rdata(video_rsp_rdata),
  .visible_out(quad_visible),.hsync_out(quad_hs),.vsync_out(quad_vs),
  .color_index(quad_color),.packed_index(quad_packed),.pixel_half(quad_half),.fault(quad_fault));
 wire quad_window,quad_border;
 generate if(COMPACT_DISPLAY)begin:compact
  wire early_window,early_border;reg late_window=0,late_border=0;
  palim_pvga1a_graphics_scanout_ram #(.RAM_STYLE({WINDOW_RAM_STYLE,", no_rw_check"})) scanout(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.visible(source_visible),
   .hsync(hs),.vsync(vs),.line_start(line_start),.group_start(group_start),.stop(!run),
   .clocking_mode(clocking_mode),.graphics_mode(graphics_mode),.groups(active_groups),.full_rate(full_rate),
   .dot_index(dot_index),.group_addr({panned_address[15:2],2'b0}),
   .fetch_group(fetch_group),.video_valid(video_valid),.video_reserved(video_reserved),.video_addr(video_addr),
   .video_ready(video_ready),.video_rsp_valid(video_rsp_valid),.video_rsp_stored(video_rsp_stored),.video_rsp_rdata(video_rsp_rdata),
   .window_in({scaler_visible && (!display_visible || scaler_padding),scaler_visible}),.window_out({early_border,early_window}),
   .visible_out(out_visible),.hsync_out(out_hs),.vsync_out(out_vs),
   .color_index(color_index),.packed_index(packed_index),.pixel_half(pixel_half),.fault(fault));
  // The window bits leave the delay RAM one enable before the plain windows.
  always @(posedge clk)if(!reset_n || pixel_ce)begin
   if(!reset_n)begin late_window<=0;late_border<=0;end else begin late_window<=early_window;late_border<=early_border;end
  end
  assign plain_window=late_window;assign plain_border=late_border;
  wire unused_quad=&{1'b0,quad_valid,quad_reserved,quad_visible,quad_hs,quad_vs,quad_half,quad_fault,quad_addr,quad_group,quad_color,quad_packed,quad_window,quad_border};
 end else begin:quads
  wire unused_stored=video_rsp_stored;
  assign fetch_group=quad_group;assign video_valid=quad_valid;assign video_reserved=quad_reserved;assign video_addr=quad_addr;
  assign out_visible=quad_visible;assign out_hs=quad_hs;assign out_vs=quad_vs;
  assign color_index=quad_color;assign packed_index=quad_packed;assign pixel_half=quad_half;assign fault=quad_fault;
  assign plain_window=quad_window;assign plain_border=quad_border;
 end endgenerate
 palim_pvga1a_scaler_window scaler_window(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.enabled(run && timing_ok),
  .horizontal_blank(hblank),.vertical_blank(vblank),.vertical_blank_next(vblank_next),.wraps(horizontal_wrap),.visible(own_scaler_visible),.padding(own_scaler_padding));
 palim_pvga1a_video_window #(.LEAD_CYCLES(128),.RAM_DELAY(WINDOW_RAM_DELAY),.RAM_STYLE(WINDOW_RAM_STYLE)) window(.pixel_ce(pixel_ce),.clk(clk),.reset_n(quad_reset_n),.visible(scaler_visible),
  .horizontal_blank(1'b0),.vertical_blank(1'b0),.visible_out(quad_window));
 // The paired (129-enable) window is the plain window one enable later.
 reg delayed_plain_window=0;
 always @(posedge clk)if(!reset_n || pixel_ce)begin
  if(!reset_n)delayed_plain_window<=0;else delayed_plain_window<=plain_window;
 end
 assign paired_window=delayed_plain_window;
 palim_pvga1a_video_window #(.LEAD_CYCLES(128),.RAM_DELAY(WINDOW_RAM_DELAY),.RAM_STYLE(WINDOW_RAM_STYLE)) border(.pixel_ce(pixel_ce),.clk(clk),.reset_n(quad_reset_n),.visible(scaler_visible && (!display_visible || scaler_padding)),
  .horizontal_blank(1'b0),.vertical_blank(1'b0),.visible_out(quad_border));
 reg delayed_plain_border=0;
 always @(posedge clk)if(!reset_n || pixel_ce)begin
  if(!reset_n)delayed_plain_border<=0;else delayed_plain_border<=plain_border;
 end
 assign paired_border=delayed_plain_border;
 assign window_visible=graphics_mode[6] && !full_rate?paired_window:plain_window;
 assign out_border=graphics_mode[6] && !full_rate?paired_border:plain_border;
 assign ready=timing_ok && graphics_supported && width<=1024 && height!=0 && !physical_height[10] &&
  ({1'b0,crtc_config[1*8+:8]}+9'd1+{7'b0,crtc_config[3*8+5+:2]})<=({1'b0,crtc_config[0+:8]}+9'd5);
 assign configured=run && ready && address_ok && blank_ok && display_ok;
 // Position is metadata for the video output; visibility is pipelined.
 assign out_x=x;assign out_y=physical_y;
 // Raster selection. The default uses this engine's own generators exactly.
 assign raster_active_line=run && timing_ok && y<height;
 assign {x,y,physical_y,physical_line_odd,visible,hs,vs,frame_start,timing_ok,hblank,vblank,vblank_next,horizontal_wrap,blank_ok,scaler_visible,scaler_padding,display_source_x,display_origin,display_visible,display_ok}=
  SHARED_RASTER?shared_raster:{own_x,own_y,own_physical_y,own_line_odd,own_visible,own_hs,own_vs,own_frame_start,own_timing_ok,own_hblank,own_vblank,own_vblank_next,own_wrap,own_blank_ok,own_scaler_visible,own_scaler_padding,own_source_x,own_origin,own_display_visible,own_display_ok};
endmodule
