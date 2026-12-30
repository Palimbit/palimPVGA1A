// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Capacity-parameterized derivative; see profiles.json and docs/memory-profiles.md.
`timescale 1ns/1ps
// One outstanding logical byte access; backend word = one byte per plane.
// Both response interfaces are pulses and must always be consumed.
// Backend must flush outstanding responses on the same synchronous reset.
module palim_pvga1a_cpu_memory #(parameter integer MEMORY_BYTES=262144, parameter integer ADDR_BITS=$clog2(MEMORY_BYTES/4),parameter PR0_SEVEN_BIT_OFFSET=0,parameter PR1_ADDRESSING_ONLY=0) (
    input wire clk,reset_n,
    input wire req_valid,req_write,
    input wire [19:0] req_addr,
    input wire [7:0] req_wdata,
    output wire req_ready,
    output wire rsp_valid,rsp_error,
    output wire [7:0] rsp_rdata,
    input wire [3:0] memory_mode,map_mask,
    input wire [6:0] graphics_mode,
    input wire [3:0] miscellaneous,set_reset,enable_set_reset,color_compare,color_care,
    input wire odd_even_page,
    input wire [6:0] pr0a, pr0b,
    input wire [7:0] pr1,
    input wire [4:0] data_rotate,
    input wire [1:0] read_map,
    input wire [7:0] bit_mask,
    output wire mem_valid,
    input wire mem_ready,
    output wire mem_write,
    output wire [ADDR_BITS-1:0] mem_addr,
    output wire [31:0] mem_wdata,
    output wire [3:0] mem_wmask,
    input wire mem_rsp_valid,mem_rsp_error,
    input wire [31:0] mem_rsp_rdata,
    output wire [31:0] latches
);
    wire supported;
    wire [ADDR_BITS-1:0] decoded_addr;
    wire [3:0] address_mask;
    wire [1:0] decoded_read_plane;
    palim_pvga1a_cpu_window_decode #(.MEMORY_BYTES(MEMORY_BYTES),.ADDR_BITS(ADDR_BITS),.PR0_SEVEN_BIT_OFFSET(PR0_SEVEN_BIT_OFFSET),.PR1_ADDRESSING_ONLY(PR1_ADDRESSING_ONLY)) decode(
        .cpu_addr(req_addr),.memory_mode(memory_mode),.graphics_mode(graphics_mode),
        .miscellaneous(miscellaneous),.read_map(read_map),.odd_even_page(odd_even_page),
        .pr0a(pr0a),.pr0b(pr0b),.pr1(pr1),.window_hit(),.supported(supported),
        .bank_b(),.page_wrap(),.provisional(),.modified_addr(),.cpu_address_mode(),
        .cpu_ma(),.plane_addr(decoded_addr),.address_plane_mask(address_mask),
        .selected_read_plane(decoded_read_plane)
    );
    palim_pvga1a_decoded_cpu_memory #(.MEMORY_BYTES(MEMORY_BYTES),.ADDR_BITS(ADDR_BITS)) engine(
        .clk(clk),.reset_n(reset_n),.req_valid(req_valid),.req_write(req_write),
        .req_wdata(req_wdata),.req_ready(req_ready),.rsp_valid(rsp_valid),
        .rsp_error(rsp_error),.rsp_rdata(rsp_rdata),.supported(supported),
        .decoded_addr(decoded_addr),.address_mask(address_mask),
        .decoded_read_plane(decoded_read_plane),.map_mask(map_mask),
        .graphics_mode(graphics_mode),.set_reset(set_reset),.enable_set_reset(enable_set_reset),
        .color_compare(color_compare),.color_care(color_care),.data_rotate(data_rotate),
        .bit_mask(bit_mask),.mem_valid(mem_valid),.mem_ready(mem_ready),.mem_write(mem_write),
        .mem_addr(mem_addr),.mem_wdata(mem_wdata),.mem_wmask(mem_wmask),
        .mem_rsp_valid(mem_rsp_valid),.mem_rsp_error(mem_rsp_error),
        .mem_rsp_rdata(mem_rsp_rdata),.latches(latches)
    );
endmodule
