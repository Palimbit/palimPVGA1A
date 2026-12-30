// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Video top with the monitor-load comparator. It replaces
// rtl/profile256/palim_pvga1a_video.v; see monitor-overlay.json and
// doc/keen-monitor-sense.md.
`timescale 1ns/1ps
// Shared native host/VRAM/AC/DAC with text and graphics consumers.
// No register or font program is generated. The default 28.125 MHz clock
// approximates the 28.322 MHz text clock.
// Two row caches are an FPGA fetch implementation, not original chip timing.
// The built-in Input Status 0 monitor comparator is a provisional functional
// rule; monitor loading is explicit. No analogue measurement.
// Every build option defaults to the standard behaviour; see docs/options.md.
module palim_pvga1a_video #(parameter [2:0] MONITOR_LOAD=3'b111,
  parameter SHARED_RASTER=0,parameter PR1_ADDRESSING_ONLY=0,parameter PR0_SEVEN_BIT_OFFSET=0,parameter LOCKED_PR_READABLE=0,
  parameter [3:0] RESET_PR5_STATUS=0,parameter TEXT_MDA=0,parameter REGISTERED_POSITION=0,parameter PRIME_BOTH_ROW_BANKS=0,
  parameter SPLIT_ROW_CACHE=0,parameter ROW_CACHE_RAM_STYLE="M10K",parameter WINDOW_RAM_DELAY=0,parameter WINDOW_RAM_STYLE="M9K",
  parameter integer DOT_CLOCK_NUMERATOR=1007,parameter integer DOT_CLOCK_DENOMINATOR=1125,parameter EXTERNAL_DOT_ENABLE=0,parameter STATUS_FROM_REGISTERS=0,parameter MONITOR_DETECT_INPUT=0,
  // COMPACT_DISPLAY=1: the display fetch path keeps one response register and the graphics quads in block RAM;
  // a running engine stops at the first change of the mode registers since it was set up, without a second copy
  // of them to compare. A change made in the two pixel enables before the engine is primed stops it even when
  // another change has undone it by then.
  parameter COMPACT_DISPLAY=0,
  // COMPACT_HOST=1: the same registers with less logic. Register read-back
  // comes from spare words of the palette memory, a change of the display
  // format is taken from the register write that makes it, and no request is
  // taken in the 128 clocks that follow the start of a reset.
  parameter COMPACT_HOST=0,
  // FREE_RUNNING_SYNC=1, with STATUS_FROM_REGISTERS: HSYNC and VSYNC go on
  // while no engine runs, from the count of the CRTC registers.
  parameter FREE_RUNNING_SYNC=0)(
 input wire clk,reset_n,bridge_idle,
 // dot_ce: one pulse per edge of the selected video clock (VCLK0/1/2), made by
 // the board when EXTERNAL_DOT_ENABLE=1; ignored otherwise. vclk_select is
 // Miscellaneous Output bits 3:2, the clock the board has to supply (19-7,
 // 19-47); pclk_divided is Clocking Mode bit 3, PCLK = dot clock / 2 (19-13,
 // 19-51).
 input wire dot_ce,output wire [1:0] vclk_select,output wire pclk_divided,
 // monitor_detect: the DA15 monitor sense pin (19-8), read as Input Status 0
 // bit 4 (19-47) when MONITOR_DETECT_INPUT=1. The level comes from the board:
 // the RAMDAC output compared by the board's sense circuit and the monitor.
 input wire monitor_detect,
 input wire req_valid,req_io,req_write,input wire[19:0]req_addr,input wire[7:0]req_data,
 output wire req_ready,rsp_valid,rsp_error,output wire[7:0]rsp_data,
 // rsp_unclaimed: the chip does not decode this memory request (video RAM
 // disabled by Miscellaneous Output bit 1, or, with PR1[5:4]=00, address
 // outside the range of Graphics Miscellaneous bits 3:2). No error, no backend
 // access; rsp_data is a placeholder FF. See palim_pvga1a_extension_host.
 output wire rsp_unclaimed,
 output wire backend_valid,backend_write,input wire backend_ready,backend_rsp,backend_error,
 output wire[15:0]backend_addr,output wire[31:0]backend_wdata,output wire[3:0]backend_mask,input wire[31:0]backend_rdata,
 output wire video_valid,video_reserved,output wire[15:0]video_addr,input wire video_ready,video_rsp,input wire[127:0]video_data,
 output wire [11:0] raster_x,output wire [10:0] raster_y,output wire raster_visible,
 // crt_irq: the IRQ pin in AT mode, active high (19-9).
 output wire crt_irq,
 // ds16_n, sfdbk_n: pins 8 and 10 in AT mode, active low (19-9): 16-bit video
 // memory transfers, PR1 bit 2, and 16-bit BIOS ROM data path, PR1 bit 1. The
 // board makes -MEMCS16 with them and the address (19-101, figure 19).
 output wire ds16_n,sfdbk_n,
 // scan_config: the scan setup a board adapter needs (docs/scan-config-20261128.md).
 // [47:0] CRT00-CRT05, [55:48] Miscellaneous Output, [63:56] PR2 and [69:64]
 // Clocking Mode as latched when the running engine was configured; [70] the
 // graphics engine is selected; [71] display window and [72] border of the
 // current pixel, before Screen Off and video-enable blanking; [79:73] 0.
 // raster_x/raster_y give the position of the same pixel.
 output wire [79:0] scan_config,
 output wire configured,fault,hsync,vsync,output wire pixel_ce_out,raster_border,output wire[4:0]red,blue,output wire[5:0]green
);
 wire [199:0] crtc;wire [7:0] misc,pr1,pr2,pr3,pr4;wire [6:0] pr0a,pr0b,graphics;
 wire hr,hp,he,hu;wire[7:0]hd;
 reg crt_pending;
 wire status_origin;
 reg local_rsp=0;reg[7:0]local_data=0,feature=0,dac_index=0;reg[1:0]dac_component=0;reg[17:0]dac_zero=0;
 wire [7:0] monitor_status;
 palim_pvga1a_monitor_sense #(.MONITOR_LOAD(MONITOR_LOAD)) monitor(.dac_zero(dac_zero),.status(monitor_status));
 wire status0=req_io && !req_write && req_addr==20'h3c2;
 wire feature_read=req_io && !req_write && req_addr==20'h3ca;
 wire feature_write=req_io && req_write && (req_addr==20'h3da || req_addr==20'h3ba);
 // Feature Control is written at 3BAh or 3DAh as Miscellaneous Output bit 0
 // selects (19-46); bits 3, 1 and 0 are read and write (19-49). A write to the
 // other address is ignored.
 wire feature_store=feature_write && req_addr==(misc[0]?20'h3da:20'h3ba);
 // The BIOS probes the inactive CRTC address pair. Real unclaimed VGA IO is
 // an open bus, not a transaction-bus fault.
 wire inactive_crtc=req_io && (misc[0]?(req_addr==20'h3b4 || req_addr==20'h3b5):(req_addr==20'h3d4 || req_addr==20'h3d5));
 // BIOS mode setup also writes CGA/Hercules ports. They do
 // not select PVGA1A registers: preserve an unclaimed FF read/ignored write,
 // rather than converting absence of a device into a transaction fault.
 wire legacy_unclaimed=req_io && (req_addr==20'h3de || req_addr==20'h3df ||
  req_addr==20'h3d8 || req_addr==20'h3d9 || req_addr==20'h3b8 || req_addr==20'h3b9);
 wire local_select=status0 || feature_read || feature_write || inactive_crtc || legacy_unclaimed;
 assign req_ready=reset_n && !local_rsp && (local_select?1'b1:hr);
 reg accepted_io=1;
 // Native helper errors on unclaimed IO mean an open bus at the ISA boundary.
 // Retain actual VRAM/backend errors; never turn a failed memory read into FF.
 assign rsp_valid=local_rsp || hp;assign rsp_error=hp && he && !accepted_io;assign rsp_unclaimed=hp && hu;
 assign rsp_data=local_rsp?local_data:(he && accepted_io?8'hff:hd);
 wire accept=req_valid && req_ready;
 always @(posedge clk)if(!reset_n)accepted_io<=1;else if(accept)accepted_io<=req_io;
 always @(posedge clk)begin
  if(!reset_n)begin local_rsp<=0;local_data<=0;feature<=0;dac_index<=0;dac_component<=0;dac_zero<=0;end
  else begin
   local_rsp<=accept && local_select;
   if(accept && local_select)begin
    local_data<=(inactive_crtc || legacy_unclaimed)?8'hff:status0?((MONITOR_DETECT_INPUT!=0?{3'b0,monitor_detect,4'b0}:monitor_status)|{crt_pending,7'b0}):feature;
    if(feature_store)feature<=req_data & 8'h0b;
   end
   if(accept && req_io && req_write)begin
    if(req_addr==20'h3c8)begin dac_index<=req_data;dac_component<=0;end
    if(req_addr==20'h3c9)begin
     if(dac_index==0)case(dac_component)0:dac_zero[17:12]<=req_data[5:0];1:dac_zero[11:6]<=req_data[5:0];2:dac_zero[5:0]<=req_data[5:0];endcase
     if(dac_component==2)begin dac_component<=0;dac_index<=dac_index+1'b1;end else dac_component<=dac_component+1'b1;
    end
   end
  end
 end
 wire [15:0] font_a,font_b;wire [5:0] seq_clocking;wire [3:0] memory_mode,gc_misc,color;
 wire text_ok,graphics_ok,blink,line_graphics,video_enabled,pan_compat;
 wire [3:0] hpan;wire [7:0] packed_color;wire [17:0] palette_rgb;
 localparam WAIT_CONFIG=0,RESET_ENGINE=1,LOAD=2,PRIME=3,RUN=4,DRAIN=5;
 reg [2:0] state=WAIT_CONFIG;
 reg selected_graphics=0,saved_fullrate=0,saved_sparse=0;
 reg [199:0] saved_crtc=0;
 reg [7:0] saved_misc=0;reg [5:0] saved_clocking=0;
 reg [7:0] scan_pr2;reg scan_window;
 reg [269:0] last_config=0,saved_signature=0;reg [15:0] stable=0;
 reg [199:0] geometry_crtc,render_crtc;
 always @*begin
  geometry_crtc=crtc;
  geometry_crtc[10*8+:48]=0; // Cursor and Start Address are live display controls.
  geometry_crtc[8*8+5+:2]=0;
  render_crtc=saved_crtc;
  render_crtc[10*8+:48]=crtc[10*8+:48];
  render_crtc[8*8+5+:2]=crtc[8*8+5+:2];
 end
 // Chain4/unchained CPU access changes do not restart an unchanged display.
 wire sparse_display=gc_misc[1] && !memory_mode[2];
 wire [269:0] live_config={geometry_crtc,misc,(seq_clocking & 6'b011111),font_a,font_b,pr2,(pr3 & 8'he7),
  graphics[6:4],sparse_display,pr4[1:0],text_ok,graphics_ok};
 // The dot clock is divided only by Sequencer Clocking Mode bit 3 (PVGA1A
 // 19-51). PR2 bit 0 sets the horizontal sync timing (19-90) and is not a
 // second divide.
 wire pixel_ce;
 assign vclk_select=misc[3:2];assign pclk_divided=seq_clocking[3];
 generate if(EXTERNAL_DOT_ENABLE)begin:external_dot
  // The video clock comes from outside the chip (19-7, 19-8); the divide by
  // two for 320/360 pixels stays inside. A change of the divide restarts the
  // pair, so the first dot after it is a pixel.
  reg dot_phase,previous_divided;
  always @(posedge clk)begin
   previous_divided<=saved_clocking[3];
   if(!reset_n || previous_divided!=saved_clocking[3])dot_phase<=0;
   else if(dot_ce)dot_phase<=!dot_phase;
  end
  assign pixel_ce=reset_n && dot_ce && (!saved_clocking[3] || !dot_phase);
 end else begin:internal_dot
  wire unused_dot_ce=dot_ce;
  palim_pvga1a_video_tick #(.NUMERATOR(DOT_CLOCK_NUMERATOR),.DENOMINATOR(DOT_CLOCK_DENOMINATOR)) pixels(.clk(clk),.reset_n(reset_n),.clock_select(saved_misc[3:2]),
   .divided(saved_clocking[3]),.pixel_ce(pixel_ce));
 end endgenerate
 wire engine_reset_n=reset_n && state!=WAIT_CONFIG && state!=RESET_ENGINE;
 wire [5:0] consumer_clocking=saved_clocking & 6'b010111;
 wire t_ready,t_config,t_fault,t_valid,t_reserved,t_rsp,t_mem_ready;
 wire g_ready,g_config,g_fault,g_valid,g_reserved,g_rsp,g_mem_ready;
 wire [15:0] t_addr,g_addr;wire [127:0] consumer_data;
 wire [3:0] t_color,g_color;wire [7:0] g_packed;wire g_half;
 wire t_visible,t_hs,t_vs,t_window,t_border,g_visible,g_hs,g_vs,g_window,g_border;
 wire [11:0] t_x,g_x;wire [10:0] t_y,g_y;
 wire engine_ready=selected_graphics?g_ready:t_ready;
 wire engine_configured=selected_graphics?g_config:t_config;
 wire engine_fault=selected_graphics?g_fault:t_fault;
 wire source_valid=selected_graphics?g_valid:t_valid;
 wire source_reserved=selected_graphics?g_reserved:t_reserved;
 wire [15:0] source_addr=selected_graphics?g_addr:t_addr;
 wire consumer_ready,consumer_rsp,port_idle,port_fault,gather_idle,gather_fault;
 wire port_valid,port_reserved,port_ready,port_rsp;wire [15:0] port_addr;
 wire [127:0] port_data;
 assign t_mem_ready=consumer_ready && !selected_graphics;
 assign g_mem_ready=consumer_ready && selected_graphics;
 assign t_rsp=consumer_rsp && !selected_graphics;
 assign g_rsp=consumer_rsp && selected_graphics;
 // COMPACT_DISPLAY: palim_pvga1a_video_transport takes the place of the port
 // and the gather, which stay in the source with their reset held and no load.
 wire wide_reset_n=reset_n && COMPACT_DISPLAY==0;
 wire wide_ready,wide_rsp,wide_port_idle,wide_port_fault,wide_valid,wide_reserved,wide_gather_idle,wide_gather_fault;
 wire [127:0] wide_data;wire [15:0] wide_addr;wire consumer_stored;
 palim_pvga1a_video_port enabled_port(.clk(clk),.reset_n(wide_reset_n),.pixel_ce(pixel_ce),
  .source_valid(source_valid),.source_reserved(source_reserved),.source_addr(source_addr),
  .source_ready(wide_ready),.source_rsp(wide_rsp),.source_data(wide_data),
  .video_valid(port_valid),.video_reserved(port_reserved),.video_addr(port_addr),
  .video_ready(port_ready),.video_rsp(port_rsp),.video_data(port_data),.idle(wide_port_idle),.fault(wide_port_fault));
 palim_pvga1a_video_gather gather(.clk(clk),.reset_n(wide_reset_n),.sparse(selected_graphics && saved_sparse),
  .source_valid(port_valid),.source_reserved(port_reserved),.source_addr(port_addr),
  .source_ready(port_ready),.source_rsp(port_rsp),.source_data(port_data),
  .video_valid(wide_valid),.video_reserved(wide_reserved),.video_addr(wide_addr),
  .video_ready(video_ready),.video_rsp(video_rsp),.video_data(video_data),.idle(wide_gather_idle),.fault(wide_gather_fault));
 generate if(COMPACT_DISPLAY)begin:compact_transport
  palim_pvga1a_video_transport transport(.clk(clk),.reset_n(reset_n),.pixel_ce(pixel_ce),.sparse(selected_graphics && saved_sparse),
   .source_valid(source_valid),.source_reserved(source_reserved),.source_addr(source_addr),
   .source_ready(consumer_ready),.source_rsp(consumer_rsp),.source_stored(consumer_stored),.source_data(consumer_data),
   .video_valid(video_valid),.video_reserved(video_reserved),.video_addr(video_addr),
   .video_ready(video_ready),.video_rsp(video_rsp),.video_data(video_data),
   .port_idle(port_idle),.gather_idle(gather_idle),.port_fault(port_fault),.gather_fault(gather_fault));
  wire unused_wide=&{1'b0,wide_ready,wide_rsp,wide_port_idle,wide_port_fault,wide_valid,wide_reserved,wide_gather_idle,wide_gather_fault,wide_data,wide_addr,port_valid,port_reserved,port_addr,port_data};
 end else begin:wide_transport
  assign consumer_ready=wide_ready;assign consumer_rsp=wide_rsp;assign consumer_data=wide_data;assign consumer_stored=1'b0;
  assign port_idle=wide_port_idle;assign port_fault=wide_port_fault;assign gather_idle=wide_gather_idle;assign gather_fault=wide_gather_fault;
  assign video_valid=wide_valid;assign video_reserved=wide_reserved;assign video_addr=wide_addr;
 end endgenerate
 // config_moved: the display format differs from the previous clock.
 // signature_moved: it differs from the format the engine was started with.
 wire config_moved,signature_moved,host_config_change;
 generate if(COMPACT_HOST)begin:compact_config
  reg [2:0] derived=0;reg moved_since_start=0;
  assign config_moved=host_config_change || derived!={sparse_display,text_ok,graphics_ok};
  assign signature_moved=moved_since_start || config_moved;
  always @(posedge clk)begin
   if(!reset_n)begin derived<=0;moved_since_start<=0;end
   else begin
    derived<={sparse_display,text_ok,graphics_ok};
    if(state==WAIT_CONFIG)moved_since_start<=0;else if(config_moved)moved_since_start<=1;
   end
  end
 end else begin:compared_config
  assign config_moved=live_config!=last_config;assign signature_moved=live_config!=saved_signature;
 end endgenerate
 // The mode registers differ from those the engine was set up with.
 reg display_moved=0;
 wire config_taken=state==WAIT_CONFIG && (text_ok || graphics_ok) && stable==65535 && bridge_idle && port_idle && gather_idle;
 wire config_differs=(COMPACT_DISPLAY && !COMPACT_HOST)?(display_moved || config_moved):signature_moved;
 always @(posedge clk)begin
  if(!reset_n || config_taken)display_moved<=0;else if(config_moved)display_moved<=1;
 end
 always @(posedge clk)begin
  if(!reset_n)begin
   state<=WAIT_CONFIG;stable<=0;last_config<=0;saved_signature<=0;
   selected_graphics<=0;saved_crtc<=0;saved_misc<=0;saved_clocking<=0;scan_pr2<=0;saved_fullrate<=0;saved_sparse<=0;
  end else begin
   if(config_moved)begin last_config<=live_config;stable<=0;end
   else if(stable!=65535)stable<=stable+1'b1;
   case(state)
    WAIT_CONFIG:if((text_ok || graphics_ok) && stable==65535 && bridge_idle && port_idle && gather_idle)begin
     selected_graphics<=!text_ok;saved_crtc<=crtc;saved_misc<=misc;saved_clocking<=seq_clocking;scan_pr2<=pr2;
     saved_fullrate<=pr4[0];saved_sparse<=sparse_display;
     saved_signature<=live_config;state<=RESET_ENGINE;
    end
    RESET_ENGINE:if(pixel_ce)state<=LOAD;
    LOAD:if(pixel_ce)state<=PRIME;
    // With STATUS_FROM_REGISTERS the engine starts at the origin of the
    // register count, which never restarts.
    PRIME:if(config_differs)state<=DRAIN;else if(engine_ready && pixel_ce && status_origin)state<=RUN;
    RUN:if(config_differs)state<=DRAIN;
    DRAIN:if(!source_reserved && port_idle && gather_idle && bridge_idle)state<=WAIT_CONFIG;
    default:state<=WAIT_CONFIG;
   endcase
  end
 end
 // SHARED_RASTER: one raster serves whichever engine is selected. The engines
 // are mutually exclusive and restart together through engine_reset_n.
 wire [72:0] shared_raster;wire [3:0] text_raster_dots;wire text_raster_active,graphics_raster_active;
 generate if(SHARED_RASTER)begin:shared
  palim_pvga1a_raster raster(.clk(clk),.reset_n(engine_reset_n),.pixel_ce(pixel_ce),.run(state==RUN),.load_config(state==LOAD),
   .graphics(selected_graphics),.crtc_config(render_crtc),.miscellaneous_output(saved_misc),.clocking_mode(consumer_clocking),
   .character_dots(selected_graphics?4'd8:text_raster_dots),.active_line(selected_graphics?graphics_raster_active:text_raster_active),.raster_out(shared_raster));
 end else begin:separate
  assign shared_raster=73'd0;
 end endgenerate
 palim_pvga1a_text_engine #(.SHARED_RASTER(SHARED_RASTER),.REGISTERED_POSITION(REGISTERED_POSITION),.PRIME_BOTH_ROW_BANKS(PRIME_BOTH_ROW_BANKS),.SPLIT_ROW_CACHE(SPLIT_ROW_CACHE),.ROW_CACHE_RAM_STYLE(ROW_CACHE_RAM_STYLE),.PR1_ADDRESSING_ONLY(PR1_ADDRESSING_ONLY),.COMPACT_DISPLAY(COMPACT_DISPLAY)) text_engine(.shared_raster(shared_raster),.half_glyph_scan(1'b0),.raster_active_line(text_raster_active),.raster_dots(text_raster_dots),.clk(clk),.pixel_ce(pixel_ce),
  .reset_n(engine_reset_n && !selected_graphics),.run(state==RUN && !selected_graphics),.load_config(state==LOAD),
  .crtc_config(render_crtc),.miscellaneous_output(saved_misc),.clocking_mode(consumer_clocking),
  .font_a_offset(font_a),.font_b_offset(font_b),.pr1(pr1),.pr2(pr2),.pr3(pr3),.text_supported(text_ok),.blink_enabled(blink),
  .line_graphics_enabled(line_graphics),.horizontal_panning(hpan),.panning_compatibility(pan_compat),
  .ready(t_ready),.configured(t_config),.fault(t_fault),.video_valid(t_valid),.video_reserved(t_reserved),
  .video_addr(t_addr),.video_ready(t_mem_ready),.video_rsp_valid(t_rsp),.video_rsp_rdata(consumer_data),
  .out_x(t_x),.out_y(t_y),.color_index(t_color),.out_visible(t_visible),.out_hs(t_hs),.out_vs(t_vs),.window_visible(t_window),.out_border(t_border));
 palim_pvga1a_graphics_engine #(.SHARED_RASTER(SHARED_RASTER),.WINDOW_RAM_DELAY(WINDOW_RAM_DELAY),.WINDOW_RAM_STYLE(WINDOW_RAM_STYLE),.PR1_ADDRESSING_ONLY(PR1_ADDRESSING_ONLY),.COMPACT_DISPLAY(COMPACT_DISPLAY)) graphics_engine(.video_rsp_stored(consumer_stored),.shared_raster(shared_raster),.raster_active_line(graphics_raster_active),.clk(clk),.pixel_ce(pixel_ce),
  .reset_n(engine_reset_n && selected_graphics),.run(state==RUN && selected_graphics),.load_config(state==LOAD),
  .crtc_config(render_crtc),.miscellaneous_output(saved_misc),.clocking_mode(consumer_clocking),.graphics_mode(graphics),
  .pr1_high(pr1[7:6]),.pr3(pr3),.horizontal_panning(hpan),.graphics_supported(graphics_ok),.panning_compatibility(pan_compat),
  .full_rate(saved_fullrate),.sparse_words(saved_sparse),.ready(g_ready),.configured(g_config),.fault(g_fault),
  .video_valid(g_valid),.video_reserved(g_reserved),.video_addr(g_addr),.video_ready(g_mem_ready),
  .video_rsp_valid(g_rsp),.video_rsp_rdata(consumer_data),.color_index(g_color),.packed_index(g_packed),
  .pixel_half(g_half),.out_visible(g_visible),.out_hs(g_hs),.out_vs(g_vs),.window_visible(g_window),.out_border(g_border),.out_x(g_x),.out_y(g_y));
 assign configured=state==RUN && engine_configured;
 assign fault=port_fault || gather_fault || (state==PRIME || state==RUN) && engine_fault;
 assign color=selected_graphics?g_color:t_color;
 assign packed_color=g_packed;
 // A running fallback supplies status timing while the host programs a mode.
 reg [9:0] fallback_x=0,fallback_y=0;
 always @(posedge clk)begin
  if(!reset_n)begin fallback_x<=0;fallback_y<=0;end
  else if(fallback_x==899)begin fallback_x<=0;fallback_y<=fallback_y==448?0:fallback_y+1'b1;end
  else fallback_x<=fallback_x+1'b1;
 end
 wire engine_active=configured?(selected_graphics?(g_window && !g_border):(t_visible && t_window && !t_border)):
  (fallback_x<720 && fallback_y<400);
 wire output_vs=selected_graphics?g_vs:t_vs;
 wire engine_retrace=configured?(saved_misc[7]?!output_vs:output_vs):(fallback_y>=412 && fallback_y<414);
 // STATUS_FROM_REGISTERS: Input Status 1 (19-48) comes from the CRTC counters
 // as the registers define them (19-56 to 19-63), whether or not an engine
 // accepts the mode. The dot clock is the live selection of Miscellaneous
 // Output bits 3:2 (19-47), divided by Clocking Mode bit 3 (19-51); a character
 // is 8 or 9 dots (Clocking Mode bit 0) or 7, 9 or 10 (PR2 bits 4:3, 19-90).
 // The horizontal count runs to CRT00+5 characters, display enable to CRT01+1;
 // the scan line count runs to the vertical total ({CRT07[5],CRT07[0],CRT06}+2),
 // at half the line rate with CRT17 bit 2, and the display to
 // {CRT07[6],CRT07[1],CRT12}+1 lines. Vertical retrace starts at
 // {CRT07[7],CRT07[2],CRT10} and ends where the line count matches CRT11[3:0].
 // The count runs on through reconfigurations; an engine starts its own CRTC
 // count (start address, panning) within four pixels of the count's origin,
 // so 3DAh stands to them as on the chip.
 wire status_active,status_retrace,status_display_end;
 wire count_hs,count_vs,count_shown;
 generate if(STATUS_FROM_REGISTERS)begin:register_status
  wire status_dot;
  if(EXTERNAL_DOT_ENABLE)begin:external_status_dot
   reg status_phase,status_divided;
   always @(posedge clk)begin
    status_divided<=seq_clocking[3];
    if(!reset_n || status_divided!=seq_clocking[3])status_phase<=0;
    else if(dot_ce)status_phase<=!status_phase;
   end
   assign status_dot=reset_n && dot_ce && (!seq_clocking[3] || !status_phase);
  end else begin:internal_status_dot
   palim_pvga1a_video_tick #(.NUMERATOR(DOT_CLOCK_NUMERATOR),.DENOMINATOR(DOT_CLOCK_DENOMINATOR)) status_pixels(.clk(clk),.reset_n(reset_n),
    .clock_select(misc[3:2]),.divided(seq_clocking[3]),.pixel_ce(status_dot));
  end
  wire [3:0] status_dots=(pr2[4:3]==2'd0) ? (seq_clocking[0] ? 4'd8 : 4'd9) : (pr2[4:3]==2'd1) ? 4'd7 : (pr2[4:3]==2'd2) ? 4'd9 : 4'd10;
  wire [8:0] status_total={1'b0,crtc[0+:8]}+9'd5;
  wire [8:0] status_display={1'b0,crtc[8+:8]}+9'd1;
  wire [10:0] status_lines={1'b0,crtc[7*8+5],crtc[7*8+0],crtc[6*8+:8]}+11'd2;
  wire [10:0] status_shown={1'b0,crtc[7*8+6],crtc[7*8+1],crtc[18*8+:8]}+11'd1;
  wire [9:0] status_retrace_start={crtc[7*8+7],crtc[7*8+2],crtc[16*8+:8]};
  reg [3:0] status_dot_count;reg [8:0] status_char;reg [10:0] status_line;reg status_half,status_in_retrace;
  wire status_line_end=status_dot && {1'b0,status_dot_count}+5'd1>={1'b0,status_dots} && {1'b0,status_char}+10'd1>={1'b0,status_total};
  wire status_line_step=status_line_end && (!crtc[23*8+2] || status_half);
  wire [10:0] status_next_line=({1'b0,status_line}+12'd1>={1'b0,status_lines}) ? 11'd0 : status_line+11'd1;
  always @(posedge clk)begin
   if(!reset_n)begin
    status_dot_count<=0;status_char<=0;status_line<=0;status_half<=0;status_in_retrace<=status_retrace_start==0;
   end else if(status_dot)begin
    if({1'b0,status_dot_count}+5'd1<{1'b0,status_dots})status_dot_count<=status_dot_count+4'd1;
    else begin
     status_dot_count<=0;
     if({1'b0,status_char}+10'd1<{1'b0,status_total})status_char<=status_char+9'd1;
     else begin
      status_char<=0;status_half<=crtc[23*8+2]?!status_half:1'b0;
      if(status_line_step)begin
       status_line<=status_next_line;
       if(status_next_line=={1'b0,status_retrace_start})status_in_retrace<=1;
       else if(status_next_line[3:0]==crtc[17*8+:4])status_in_retrace<=0;
      end
     end
    end
   end
  end
  assign status_active=status_char<status_display && status_line<status_shown;
  assign status_retrace=status_in_retrace;
  assign status_display_end=status_line_step && status_next_line==status_shown;
  assign status_origin=status_char==0 && status_line==0 && status_dot_count<4;
  // Horizontal retrace starts at character CRT04 and ends where the count
  // matches CRT05[4:0], both CRT05[6:5] characters later (19-57). No retrace
  // comes out with CRT17 bit 7 = 0. Miscellaneous Output bits 6 and 7 at 1
  // make HSYNC and VSYNC negative (19-47).
  if(FREE_RUNNING_SYNC)begin:count_sync
   reg in_retrace,out_hs,out_vs;
   wire [8:0] undelayed=status_char-{7'b0,crtc[5*8+5+:2]};
   always @(posedge clk)begin
    if(!reset_n || !crtc[23*8+7])in_retrace<=0;
    else if(undelayed=={1'b0,crtc[4*8+:8]})in_retrace<=1;
    else if(undelayed[4:0]==crtc[5*8+:5])in_retrace<=0;
    out_hs<=in_retrace^misc[6];out_vs<=(status_in_retrace && crtc[23*8+7])^misc[7];
   end
   reg out_shown;
   always @(posedge clk)out_shown<=status_line<status_shown && crtc[23*8+7];
   assign count_hs=out_hs;assign count_vs=out_vs;assign count_shown=out_shown;
  end else begin:no_count_sync
   assign count_hs=1;assign count_vs=1;assign count_shown=0;
  end
 end else begin:engine_status
  assign status_active=0;assign status_retrace=0;assign status_display_end=0;assign status_origin=1;
  assign count_hs=1;assign count_vs=1;assign count_shown=0;
 end endgenerate
 wire active=STATUS_FROM_REGISTERS?status_active:engine_active;
 wire retrace=STATUS_FROM_REGISTERS?status_retrace:engine_retrace;
 // Vertical retrace interrupt (19-9, 19-47, 19-60). The flip-flop is set at the
 // end of the vertical display while CRT11 bit 4 is 1; CRT11 bit 4 = 0 clears it
 // and holds it clear. Input Status 0 bit 7 reads it; the IRQ pin follows it
 // when CRT11 bit 5 (active low) enables the interrupt. The end of the vertical
 // display is taken from the register count with STATUS_FROM_REGISTERS, and
 // from the line count of the running engine, or the fixed count, otherwise. A
 // change from one of these to the other is not an end of the display.
 wire [10:0] last_shown_line={1'b0,saved_crtc[7*8+6],saved_crtc[7*8+1],saved_crtc[18*8+:8]};
 wire engine_shown=(selected_graphics?g_y:t_y)<=last_shown_line;
 wire crt_shown=configured?engine_shown:fallback_y<400;
 reg crt_shown_before,crt_configured_before;
 wire crt_display_end=STATUS_FROM_REGISTERS?status_display_end:(crt_shown_before && !crt_shown && configured==crt_configured_before);
 always @(posedge clk)begin
  crt_shown_before<=crt_shown;crt_configured_before<=configured;
  if(!reset_n || !crtc[17*8+4])crt_pending<=0;
  else if(crt_display_end)crt_pending<=1;
 end
 assign ds16_n=!pr1[2];assign sfdbk_n=!pr1[1];
 assign crt_irq=crt_pending && !crtc[17*8+5];
 palim_pvga1a_color_host #(.COMPACT_HOST(COMPACT_HOST),.TEXT_BLINK(1),.TEXT_NINE_DOT(1),.TEXT_PANNING(1),.TEXT_SPLIT_PANNING(1),.OVERSCAN(1),.GRAPHICS_PANNING(1),.TEXT_MDA(TEXT_MDA),.RESET_PR5_STATUS(RESET_PR5_STATUS),.PR0_SEVEN_BIT_OFFSET(PR0_SEVEN_BIT_OFFSET),.LOCKED_PR_READABLE(LOCKED_PR_READABLE),.PR1_ADDRESSING_ONLY(PR1_ADDRESSING_ONLY)) host(
  .clk(clk),.reset_n(reset_n),.pixel_ce(pixel_ce),.req_valid(accept && !local_select),.req_io(req_io),.req_write(req_write),
  .req_addr(req_addr),.req_wdata(req_data),.req_ready(hr),.rsp_valid(hp),.rsp_error(he),.rsp_rdata(hd),.rsp_unclaimed(hu),
  .backend_valid(backend_valid),.backend_write(backend_write),.backend_ready(backend_ready),.backend_addr(backend_addr),
  .backend_wdata(backend_wdata),.backend_mask(backend_mask),.backend_rsp(backend_rsp),.backend_error(backend_error),
  .backend_rdata(backend_rdata),.latches(),.crtc_config(crtc),.miscellaneous_output(misc),.clocking_mode(seq_clocking),
  .memory_mode(memory_mode),.font_a_offset(font_a),.font_b_offset(font_b),.pr1(pr1),.pr2(pr2),.pr3(pr3),.pr4(pr4),
  .pr0a(pr0a),.pr0b(pr0b),.graphics_mode(graphics),.gc_miscellaneous(gc_misc),.display_active(active),.vertical_retrace(retrace),
  .pixel(color),.packed_pixel(packed_color),.overscan_pixel(selected_graphics?g_border:t_border),.pixel_valid(selected_graphics?g_visible:t_visible),
  .pixel_half(selected_graphics && g_half),.pixel_rgb(palette_rgb),.video_enabled(video_enabled),
  .graphics_supported(graphics_ok),.text_supported(text_ok),.blink_enabled(blink),.line_graphics_enabled(line_graphics),
  .horizontal_panning(hpan),.panning_compatibility(pan_compat),.config_change(host_config_change));
 reg palette_border=0;
 reg palette_shown=0,assembly_shown=0;
 reg palette_visible=0,palette_hs=1,palette_vs=1,assembly_hs=1,assembly_vs=1;
 reg [11:0] palette_x=0;reg [10:0] palette_y=0;reg ce_output=0;
 always @(posedge clk)begin
  ce_output<=pixel_ce;
  if(!reset_n)begin
   scan_window<=0;palette_border<=0;palette_x<=0;palette_y<=0;palette_visible<=0;palette_hs<=1;palette_vs<=1;palette_shown<=0;assembly_shown<=0;assembly_hs<=1;assembly_vs<=1;ce_output<=0;
  end else if(pixel_ce)begin
   palette_border<=selected_graphics?g_border:t_border;
   scan_window<=(selected_graphics?g_window:t_window) && configured;
   palette_x<=selected_graphics?g_x:t_x;palette_y<=selected_graphics?g_y:t_y;
   palette_visible<=(selected_graphics?g_window:t_window) && video_enabled && !seq_clocking[5] && configured;
   assembly_hs<=g_hs;assembly_vs<=g_vs;assembly_shown<=engine_shown;
   palette_shown<=configured && (selected_graphics && graphics[6] && !saved_fullrate?assembly_shown:engine_shown);
   palette_hs<=selected_graphics?(graphics[6] && !saved_fullrate?assembly_hs:g_hs):t_hs;
   palette_vs<=selected_graphics?(graphics[6] && !saved_fullrate?assembly_vs:g_vs):t_vs;
  end
 end
 assign pixel_ce_out=ce_output;assign raster_border=palette_border && palette_visible;
 assign raster_x=palette_x;assign raster_y=palette_y;assign raster_visible=palette_visible;
 assign scan_config={7'b0,palette_border,scan_window,selected_graphics,saved_clocking,scan_pr2,saved_misc,saved_crtc[47:0]};
 // The engines' syncs from the first dot of the display window on; the count's
 // from the moment the engine stops. An engine starts at the count's origin.
 reg engine_syncs;
 always @(posedge clk)
  if(!reset_n || state!=RUN)engine_syncs<=0;
  else if(scan_window)engine_syncs<=1;
 wire count_syncs=FREE_RUNNING_SYNC && STATUS_FROM_REGISTERS && !engine_syncs;
 assign hsync=count_syncs?count_hs:palette_hs;
 // Feature Control bit 3 makes the VSYNC output the OR of vertical sync and
 // vertical display enable (19-49). A reading: the OR is taken before the
 // polarity of Miscellaneous Output bit 7, so the pin is at its active level
 // during both.
 wire vertical_shown=count_syncs?count_shown:palette_shown;
 assign vsync=feature[3] && vertical_shown?!(count_syncs?misc[7]:saved_misc[7]):count_syncs?count_vs:palette_vs;
 // The DAC latches one pixel per PCLK (19-13), the dot clock, divided by two
 // when Clocking Mode bit 3 is set (19-51). The palette lookup runs on every
 // fabric edge and moves on to the next pixel before the period ends, so the
 // colour of the period is the one shown at its first edge.
 reg [17:0] held_rgb;
 always @(posedge clk)if(!reset_n)held_rgb<=0;else if(ce_output)held_rgb<=palette_rgb;
 wire [17:0] output_rgb=ce_output?palette_rgb:held_rgb;
 assign red=palette_visible?output_rgb[17:13]:0;
 assign green=palette_visible?output_rgb[11:6]:0;
 assign blue=palette_visible?output_rgb[5:1]:0;
endmodule
