// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// One raster for the mutually exclusive text and graphics engines: timing,
// blanking, scaler window and display skew, selected by the SHARED_RASTER
// option of the engines. Pixel formats, addresses, buffers and pipeline
// latencies remain in the engines. graphics selects the multiple-shift
// blanking policy; character_dots and active_line come from the running engine.
// raster_out = {x,y,physical_y,physical_line_odd,visible,hsync,vsync,frame_start,
//   timing_ok,hblank,vblank,vblank_next,horizontal_wrap,blank_ok,scaler_visible,
//   scaler_padding,display_source_x,display_origin,display_visible,display_ok}.
// Define PALIM_PVGA1A_DSP_MULTIPLIERS to request embedded multipliers for the
// character-width products of this module; undefined leaves the tool default.
`ifdef PALIM_PVGA1A_DSP_MULTIPLIERS
(* multstyle = "dsp" *)
`endif
module palim_pvga1a_raster(
 input wire clk,reset_n,pixel_ce,run,load_config,graphics,
 input wire [199:0] crtc_config,input wire [7:0] miscellaneous_output,
 input wire [5:0] clocking_mode,input wire [3:0] character_dots,
 input wire active_line,output wire [72:0] raster_out
);
 wire [11:0] x,total_x,width,display_source_x,display_origin;
 wire [10:0] y,physical_y;wire physical_line_odd;
 wire visible,hs,vs,frame_start,timing_ok,hblank,vblank,vblank_next,horizontal_wrap,blank_ok,scaler_visible,scaler_padding,display_visible,display_ok;
 wire [10:0] total_y={1'b0,crtc_config[7*8+5],crtc_config[7*8],crtc_config[6*8+:8]}+11'd2;
 wire [10:0] next_y=crtc_config[23*8+2] && !physical_line_odd?y:(y==total_y-1?11'd0:y+11'd1);
 assign total_x=({1'b0,crtc_config[0+:8]}+12'd5)*character_dots;
 assign width=({1'b0,crtc_config[8+:8]}+12'd1)*character_dots;
 palim_pvga1a_timing timing(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.run(run),.load_config(load_config),
  .crtc_config(crtc_config),.miscellaneous_output(miscellaneous_output),.clocking_mode(clocking_mode),.character_dots(character_dots),
  .config_supported(timing_ok),.x(x),.y(y),.visible(visible),.hsync(hs),.vsync(vs),.frame_start(frame_start),.physical_y(physical_y),.physical_line_odd(physical_line_odd));
 palim_pvga1a_blanking #(.RUNTIME_SHIFT(1)) blanking(.multiple_shift(graphics),.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.enabled(run && timing_ok),
  .frame_start(frame_start),.x(x),.y(y),.next_y(next_y),.crtc_config(crtc_config),.clocking_mode(clocking_mode),.character_dots(character_dots),
  .horizontal_blank(hblank),.vertical_blank(vblank),.vertical_blank_next(vblank_next),.horizontal_active_wraps(horizontal_wrap),.config_supported(blank_ok));
 palim_pvga1a_scaler_window scaler_window(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.enabled(run && timing_ok),
  .horizontal_blank(hblank),.vertical_blank(vblank),.vertical_blank_next(vblank_next),.wraps(horizontal_wrap),.visible(scaler_visible),.padding(scaler_padding));
 palim_pvga1a_display_skew display_shift(.pixel_ce(pixel_ce),.clk(clk),.reset_n(reset_n),.frame_start(frame_start),
  .active_line(active_line),.x(x),.base_width(width),.total_width(total_x),.skew(crtc_config[3*8+5+:2]),.character_dots(character_dots),
  .source_x(display_source_x),.origin(display_origin),.visible(display_visible),.config_supported(display_ok));
 assign raster_out={x,y,physical_y,physical_line_odd,visible,hs,vs,frame_start,timing_ok,hblank,vblank,vblank_next,horizontal_wrap,blank_ok,scaler_visible,scaler_padding,display_source_x,display_origin,display_visible,display_ok};
endmodule
