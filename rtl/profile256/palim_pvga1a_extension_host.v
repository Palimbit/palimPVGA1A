// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Logical I/O and CPU frontend, without storage.
// Paradise 256 KiB host with PR3 group/polarity locks.
// PR2/3/4 are raw outputs consumed by the extension video/address adapters.
// Connect backend to a matching 32-bit planar adapter. No processor core here.
// Serialize IO and memory so each response has unambiguous ownership.
// The chip decodes a memory cycle only when Miscellaneous Output bit 1 enables
// CPU access to the video RAM (PVGA1A 19-47) and the address is inside the
// range selected by Graphics Miscellaneous bits 3:2 (19-70). With PR1[5:4]
// other than 00 the chip maps the memory elsewhere (19-89); the model does not
// implement those maps and treats every address as claimed, so that the
// request is refused with an error. Any other memory
// request is not claimed: it is answered with rsp_unclaimed, without error,
// and never reaches the backend. rsp_rdata is then FF as a placeholder; the
// chip drives nothing. A claimed request that this model cannot serve still
// answers with rsp_error.
// SHADOW_READ is passed to the register modules.
module palim_pvga1a_extension_host #(parameter [3:0] RESET_PR5_STATUS=0,parameter PR0_SEVEN_BIT_OFFSET=0,parameter LOCKED_PR_READABLE=0,parameter PR1_ADDRESSING_ONLY=0,parameter SHADOW_READ=0) (
    input wire clk,reset_n,
    input wire req_valid,req_io,req_write,
    input wire [19:0] req_addr,
    input wire [7:0] req_wdata,
    output wire req_ready,rsp_valid,rsp_error,
    output wire [7:0] rsp_rdata,
    output wire req_memory_claimed,rsp_unclaimed,
    output wire backend_valid,backend_write,input wire backend_ready,
    output wire [15:0] backend_addr,output wire [31:0] backend_wdata,
    output wire [3:0] backend_mask,input wire backend_rsp,backend_error,
    input wire [31:0] backend_rdata,
    output wire [31:0] latches,
    output wire [199:0] crtc_config,
    output wire [7:0] miscellaneous_output,
    output wire [15:0] font_a_offset,font_b_offset,
    output wire [5:0] clocking_mode,
    output wire [3:0] memory_mode,
    output wire [7:0] pr1,pr2,pr3,pr4,
    output wire [6:0] pr0a,pr0b,
    output wire [3:0] gc_miscellaneous,
    output wire [6:0] graphics_mode,
    // shadow_state: [12:0] of the CRTC registers, [15:13] the sequencer index,
    // [19:16] the graphics index, [20] the extension registers are unlocked.
    output wire [20:0] shadow_state
);
    reg busy=0,bad_valid=0,unclaimed_valid=0;
    wire memory_window=gc_miscellaneous[3:2]==0 ? req_addr[19:17]==3'b101 :
                       gc_miscellaneous[3:2]==1 ? req_addr[19:16]==4'ha :
                       gc_miscellaneous[3:2]==2 ? req_addr[19:15]==5'b10110 :
                                                  req_addr[19:15]==5'b10111;
    assign req_memory_claimed=!req_io && miscellaneous_output[1] && (memory_window || pr1[5:4]!=0);
    assign rsp_unclaimed=unclaimed_valid;
    wire seq_select=req_io && (req_addr==20'h003c4 || req_addr==20'h003c5);
    wire gc_select=req_io && (req_addr==20'h003ce || req_addr==20'h003cf);
    wire misc_select=req_io && (req_addr==20'h003c2 || req_addr==20'h003cc);
    wire crtc_select=req_io && (miscellaneous_output[0] ?
        (req_addr==20'h003d4 || req_addr==20'h003d5) :
        (req_addr==20'h003b4 || req_addr==20'h003b5));
    wire accept=req_valid && req_ready;
    wire seq_rsp,gc_rsp,mem_rsp,seq_error,gc_error,mem_error;
    wire [7:0] seq_data,gc_data,mem_data;
    wire misc_rsp,crtc_rsp,misc_error,crtc_error;
    wire [7:0] misc_data,crtc_data;
    wire [3:0] map_mask,set_reset,enable_set_reset,color_compare,miscellaneous,color_care;
    assign gc_miscellaneous=miscellaneous;
    wire [4:0] data_rotate;
    wire [1:0] read_map;
    wire [7:0] bit_mask;
    assign req_ready=reset_n && !busy;
    assign rsp_valid=seq_rsp || gc_rsp || mem_rsp || misc_rsp || crtc_rsp || bad_valid || unclaimed_valid;
    assign rsp_error=(seq_error && seq_rsp) || (gc_error && gc_rsp) ||
        (mem_error && mem_rsp) || (misc_error && misc_rsp) || (crtc_error && crtc_rsp) || bad_valid;
    assign rsp_rdata=seq_rsp?seq_data:gc_rsp?gc_data:mem_rsp?mem_data:
        misc_rsp?misc_data:crtc_rsp?crtc_data:8'hff;
    always @(posedge clk) begin
        if(!reset_n) begin busy<=0;bad_valid<=0;unclaimed_valid<=0;end
        else begin
            bad_valid<=accept && req_io && !seq_select && !gc_select && !misc_select && !crtc_select;
            unclaimed_valid<=accept && !req_io && !req_memory_claimed;
            if(rsp_valid) busy<=0;
            if(accept) busy<=1;
        end
    end
    palim_pvga1a_misc_output #(.SHADOW_READ(SHADOW_READ)) general (
        .pr3(pr3),
        .clk(clk),.reset_n(reset_n),.req_valid(accept && misc_select),.req_write(req_write),
        .req_addr(req_addr[15:0]),.req_wdata(req_wdata),.req_ready(),
        .rsp_valid(misc_rsp),.rsp_error(misc_error),.rsp_rdata(misc_data),
        .miscellaneous_output(miscellaneous_output)
    );
    palim_pvga1a_crtc_regs #(.SHADOW_READ(SHADOW_READ)) crtc (
        .pr3(pr3),
        .clk(clk),.reset_n(reset_n),.color_io(miscellaneous_output[0]),
        .req_valid(accept && crtc_select),.req_write(req_write),
        .req_addr(req_addr[15:0]),.req_wdata(req_wdata),.req_ready(),
        .rsp_valid(crtc_rsp),.rsp_error(crtc_error),.rsp_rdata(crtc_data),.crtc_config(crtc_config),.shadow_state(shadow_state[12:0])
    );
    palim_pvga1a_sequencer_regs #(.SHADOW_READ(SHADOW_READ)) sequencer (
        .clk(clk),.reset_n(reset_n),.req_valid(accept && seq_select),.req_write(req_write),
        .req_addr(req_addr[15:0]),.req_wdata(req_wdata),.req_ready(),
        .rsp_valid(seq_rsp),.rsp_error(seq_error),.rsp_rdata(seq_data),
        .reset_control(),.clocking_mode(clocking_mode),.map_mask(map_mask),.character_map(),
        .memory_mode(memory_mode),.font_a_offset(font_a_offset),.font_b_offset(font_b_offset),.shadow_state(shadow_state[15:13])
    );
    palim_pvga1a_extension_regs #(.POWER_ON_PR5_STATUS(RESET_PR5_STATUS),.LOCKED_PR_READABLE(LOCKED_PR_READABLE),.SHADOW_READ(SHADOW_READ)) graphics (
        .clk(clk),.reset_n(reset_n),.req_valid(accept && gc_select),.req_write(req_write),
        .req_addr(req_addr[15:0]),.req_wdata(req_wdata),.req_ready(),
        .rsp_valid(gc_rsp),.rsp_error(gc_error),.rsp_rdata(gc_data),
        .set_reset(set_reset),.enable_set_reset(enable_set_reset),.color_compare(color_compare),
        .data_rotate(data_rotate),.read_map(read_map),.graphics_mode(graphics_mode),
        .miscellaneous(miscellaneous),.color_care(color_care),.bit_mask(bit_mask),
        .reset_pr1_low(2'd0),.reset_pr5_status(RESET_PR5_STATUS),.pr0a(pr0a),.pr0b(pr0b),.pr1(pr1),
        .pr2(pr2),.pr3(pr3),.pr4(pr4),.pr5(),.unlocked(shadow_state[20]),.shadow_state(shadow_state[19:16])
    );
    palim_pvga1a_cpu_memory #(.PR1_ADDRESSING_ONLY(PR1_ADDRESSING_ONLY),.PR0_SEVEN_BIT_OFFSET(PR0_SEVEN_BIT_OFFSET)) memory_access (
        .clk(clk),.reset_n(reset_n),.req_valid(accept && req_memory_claimed),.req_write(req_write),
        .req_addr(req_addr),.req_wdata(req_wdata),.req_ready(),
        .rsp_valid(mem_rsp),.rsp_error(mem_error),.rsp_rdata(mem_data),
        .memory_mode(memory_mode),.map_mask(map_mask),.graphics_mode(graphics_mode),
        .miscellaneous(miscellaneous),.set_reset(set_reset),.enable_set_reset(enable_set_reset),
        .odd_even_page(miscellaneous_output[5]),.pr0a(pr0a),.pr0b(pr0b),.pr1(pr1),
        .color_compare(color_compare),.color_care(color_care),.data_rotate(data_rotate),
        .read_map(read_map),.bit_mask(bit_mask),.mem_valid(backend_valid),.mem_ready(backend_ready),
        .mem_write(backend_write),.mem_addr(backend_addr),.mem_wdata(backend_wdata),
        .mem_wmask(backend_mask),.mem_rsp_valid(backend_rsp),.mem_rsp_error(backend_error),
        .mem_rsp_rdata(backend_rdata),.latches(latches)
    );
endmodule
