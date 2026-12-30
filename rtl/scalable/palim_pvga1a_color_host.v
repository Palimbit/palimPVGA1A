// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Capacity-parameterized derivative; see profiles.json and docs/memory-profiles.md.
`timescale 1ns/1ps
// Storage-free colour/planar host router over the register and CPU datapath
// modules; connect backend to a planar storage adapter. No video RAM here.
module palim_pvga1a_color_host #(parameter integer MEMORY_BYTES=262144, parameter integer ADDR_BITS=$clog2(MEMORY_BYTES/4),parameter TEXT_MDA=0,TEXT_BLINK=0,TEXT_NINE_DOT=0,TEXT_PANNING=0,TEXT_SPLIT_PANNING=0,OVERSCAN=0,GRAPHICS_PANNING=0,parameter [3:0] RESET_PR5_STATUS=0,parameter PR0_SEVEN_BIT_OFFSET=0,parameter LOCKED_PR_READABLE=0,parameter PR1_ADDRESSING_ONLY=0) (
    input wire clk,reset_n,req_valid,req_io,req_write,pixel_ce,
    input wire [19:0] req_addr,
    input wire [7:0] req_wdata,
    output wire req_ready,rsp_valid,rsp_error,
    output wire [7:0] rsp_rdata,
    output wire rsp_unclaimed,
    output wire backend_valid,backend_write,input wire backend_ready,
    output wire [ADDR_BITS-1:0] backend_addr,output wire [31:0] backend_wdata,
    output wire [3:0] backend_mask,input wire backend_rsp,backend_error,
    input wire [31:0] backend_rdata,output wire [31:0] latches,
    output wire [199:0] crtc_config,
    output wire [7:0] miscellaneous_output,
    input wire display_active,vertical_retrace,
    input wire [3:0] pixel,input wire [7:0] packed_pixel,input wire overscan_pixel,pixel_valid,pixel_half,
    output wire [17:0] pixel_rgb,
    output wire video_enabled,graphics_supported,text_supported,
    output wire blink_enabled,line_graphics_enabled,panning_compatibility,
    output wire [3:0] horizontal_panning,
    output wire [15:0] font_a_offset,font_b_offset,
    output wire [5:0] clocking_mode,
    output wire [3:0] memory_mode,
    output wire [7:0] pr1,pr2,pr3,pr4,
    output wire [6:0] pr0a,pr0b,
    output wire [3:0] gc_miscellaneous,
    output wire [6:0] graphics_mode
);
    wire accept=req_valid && req_ready;
    reg busy=0,local_rsp=0,local_error=0;reg [7:0] local_data=0;
    // Error/FF represents an unclaimed legacy read in this acknowledged bus.
    // Accepted backend work drains; disabling memory blocks only new requests.
    // PR4[4] tristates the DRAM control and address pins "for testing purposes"
    // (PVGA1A 19-11, 19-94). The chip still decodes the CPU cycle, so a claimed
    // request keeps answering with an error and does not reach the backend; a
    // request the chip does not claim is reported by the planar host instead.
    wire ega_read=pr4[1] && req_io && !req_write &&
        (req_addr==20'h3c1 || req_addr==20'h3c8 || req_addr==20'h3c9 ||
         req_addr==20'h3b8 || req_addr==20'h3b9 || req_addr==20'h3d8 || req_addr==20'h3d9);
    wire status0=pr4[1] && req_io && !req_write && req_addr==20'h3c2;
    wire planar_memory_claimed;
    wire blocked_memory=pr4[4] && planar_memory_claimed;
    wire local_select=ega_read || status0 || blocked_memory;
    always @(posedge clk)begin
        if(!reset_n)begin local_rsp<=0;local_error<=0;local_data<=0;end
        else begin
            local_rsp<=accept && local_select;local_error<=0;local_data<=0;
            if(accept && local_select)begin local_error<=!status0;local_data<=status0?8'h10:8'hff;end
        end
    end
    wire ac_select=req_io && (req_addr==20'h003c0 || req_addr==20'h003c1 ||
        req_addr==(miscellaneous_output[0]?20'h003da:20'h003ba));
    wire dac_select=req_io && req_addr>=20'h003c6 && req_addr<=20'h003c9;
    wire ac_ready,dac_ready,core_ready,ac_rsp,dac_rsp,core_rsp,ac_error,dac_error,core_error;
    wire [7:0] ac_data,dac_data,core_data,dac_index;

    wire ac_text_supported,ac_graphics_supported;
    // Full-rate PR4[0] has a separate byte consumer, not this nibble-pair path.
    // Full-rate and normal graphics consumers are connected outside this module.
    wire capacity_ok=pr1[7:6]<2 || (pr1[7:6]==2 && MEMORY_BYTES>=524288) || (pr1[7:6]==3 && MEMORY_BYTES==1048576);
    // Extended word wrap with CRT17[5]=0 remains ambiguous in the tables.
    wire display_layout_ok=!pr1[7] || crtc_config[20*8+6] || crtc_config[23*8+6] || crtc_config[23*8+5];
    assign graphics_supported=capacity_ok && display_layout_ok && ac_graphics_supported && !pr2[7:6];
    // Extended memory, no chain4 or clock division/blanking. Default: 8 dots
    // with AC13=0. Nine-dot default uses AC13=8; panning consumers opt in.
    assign text_supported=capacity_ok && display_layout_ok && !pr2[7:6] && !pr4[0] && ac_text_supported && memory_mode[1] && !memory_mode[3] && ((clocking_mode & 6'b010111)==6'b000001 ? (TEXT_PANNING!=0 || horizontal_panning==0):
        TEXT_NINE_DOT && (clocking_mode & 6'b010111)==0 && (TEXT_PANNING!=0 || horizontal_panning==8));
    assign req_ready=reset_n && !busy && (local_select?1'b1:ac_select?ac_ready:dac_select?dac_ready:core_ready);
    assign rsp_valid=local_rsp || ac_rsp || dac_rsp || core_rsp;
    assign rsp_error=(local_rsp && local_error) || (ac_rsp && ac_error) || (dac_rsp && dac_error) || (core_rsp && core_error);
    assign rsp_rdata=local_rsp?local_data:ac_rsp?ac_data:dac_rsp?dac_data:core_data;
    always @(posedge clk) begin
        if(!reset_n) busy<=0;
        else begin if(rsp_valid) busy<=0;if(accept) busy<=1;end
    end
    palim_pvga1a_attribute_regs #(.TEXT_MDA(TEXT_MDA),.TEXT_BLINK(TEXT_BLINK),.TEXT_NINE_DOT(TEXT_NINE_DOT),.TEXT_PANNING(TEXT_PANNING),.TEXT_SPLIT_PANNING(TEXT_SPLIT_PANNING),.OVERSCAN(OVERSCAN),.GRAPHICS_PANNING(GRAPHICS_PANNING)) attributes(.clk(clk),.reset_n(reset_n),
        .req_valid(accept && !local_select && ac_select),.req_write(req_write),.req_addr(req_addr[15:0]),
        .req_wdata(req_wdata),.req_ready(ac_ready),.rsp_valid(ac_rsp),.rsp_error(ac_error),.rsp_rdata(ac_data),
        .pixel_ce(pixel_ce),.full_rate(pr4[0]),.packed_pixel(packed_pixel),.palette_locked(pr4[2]),.ega_compatibility(pr4[1]),.color_io(miscellaneous_output[0]),.display_active(display_active),.vertical_retrace(vertical_retrace),
        .pixel(pixel),.overscan_pixel(overscan_pixel),.pixel_valid(pixel_valid),.pixel_half(pixel_half),.dac_index(dac_index),.video_enabled(video_enabled),.graphics_supported(ac_graphics_supported),
        .text_supported(ac_text_supported),.blink_enabled(blink_enabled),.line_graphics_enabled(line_graphics_enabled),.panning_compatibility(panning_compatibility),.horizontal_panning(horizontal_panning),.overscan(),.shadow_state());
    palim_pvga1a_ramdac dac(.clk(clk),.reset_n(reset_n),.req_valid(accept && !local_select && dac_select),.req_write(req_write),
        .req_addr(req_addr[15:0]),.req_wdata(req_wdata),.req_ready(dac_ready),
        .rsp_valid(dac_rsp),.rsp_error(dac_error),.rsp_rdata(dac_data),.pixel_index(dac_index),.pixel_rgb(pixel_rgb),
        .shadow_use(1'b0),.shadow_write(1'b0),.shadow_address(8'd0),.shadow_wdata(8'd0),.shadow_q());
    palim_pvga1a_extension_host #(.MEMORY_BYTES(MEMORY_BYTES),.ADDR_BITS(ADDR_BITS),.RESET_PR5_STATUS(RESET_PR5_STATUS),.PR0_SEVEN_BIT_OFFSET(PR0_SEVEN_BIT_OFFSET),.LOCKED_PR_READABLE(LOCKED_PR_READABLE),.PR1_ADDRESSING_ONLY(PR1_ADDRESSING_ONLY)) planar(.clk(clk),.reset_n(reset_n),.req_valid(accept && !local_select && !ac_select && !dac_select),
        .req_io(req_io),.req_write(req_write),.req_addr(req_addr),.req_wdata(req_wdata),
        .req_ready(core_ready),.rsp_valid(core_rsp),.rsp_error(core_error),.rsp_rdata(core_data),.req_memory_claimed(planar_memory_claimed),.rsp_unclaimed(rsp_unclaimed),
        .backend_valid(backend_valid),.backend_write(backend_write),.backend_ready(backend_ready),
        .backend_addr(backend_addr),.backend_wdata(backend_wdata),.backend_mask(backend_mask),
        .backend_rsp(backend_rsp),.backend_error(backend_error),.backend_rdata(backend_rdata),.latches(latches),.crtc_config(crtc_config),.miscellaneous_output(miscellaneous_output),
        .font_a_offset(font_a_offset),.font_b_offset(font_b_offset),.clocking_mode(clocking_mode),.memory_mode(memory_mode),.graphics_mode(graphics_mode),.gc_miscellaneous(gc_miscellaneous),.pr1(pr1),.pr2(pr2),.pr3(pr3),.pr4(pr4),.pr0a(pr0a),.pr0b(pr0b));
endmodule
