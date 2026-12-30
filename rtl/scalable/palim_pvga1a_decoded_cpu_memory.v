// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Capacity-parameterized derivative; see profiles.json and docs/memory-profiles.md.
`timescale 1ns/1ps
// Shared transaction engine for an already decoded logical byte access.
// One outstanding operation; backend word = one byte per plane.
// Both response interfaces are pulses and must always be consumed.
// Backend must flush outstanding responses on the same synchronous reset.
module palim_pvga1a_decoded_cpu_memory #(parameter integer MEMORY_BYTES=262144, parameter integer ADDR_BITS=$clog2(MEMORY_BYTES/4)) (
    input wire clk,reset_n,
    input wire req_valid,req_write,
    input wire supported,
    input wire [ADDR_BITS-1:0] decoded_addr,
    input wire [3:0] address_mask,
    input wire [1:0] decoded_read_plane,
    input wire [7:0] req_wdata,
    output wire req_ready,
    output reg rsp_valid=0,rsp_error=0,
    output reg [7:0] rsp_rdata=0,
    input wire [3:0] map_mask,
    input wire [6:0] graphics_mode,
    input wire [3:0] set_reset,enable_set_reset,color_compare,color_care,
    input wire [4:0] data_rotate,
    input wire [7:0] bit_mask,
    output wire mem_valid,
    input wire mem_ready,
    output reg mem_write=0,
    output reg [ADDR_BITS-1:0] mem_addr=0,
    output reg [31:0] mem_wdata=0,
    output reg [3:0] mem_wmask=0,
    input wire mem_rsp_valid,mem_rsp_error,
    input wire [31:0] mem_rsp_rdata,
    output wire [31:0] latches
);
    localparam IDLE=2'd0,ISSUE=2'd1,WAIT_RESPONSE=2'd2;
    reg [1:0] state=IDLE;
    wire [31:0] write_data;
    wire [3:0] write_mask;
    wire [7:0] read_data;
    reg [1:0] saved_read_map=0;
    reg saved_read_mode=0;
    reg [3:0] saved_compare=0,saved_care=0;
    wire complete=reset_n && mem_rsp_valid &&
                  ((state==WAIT_RESPONSE) || (state==ISSUE && mem_ready));
    wire read_load=complete && !mem_write && !mem_rsp_error;
    assign req_ready=reset_n && state==IDLE;
    assign mem_valid=reset_n && state==ISSUE;

    // GC05 read mode 1 remains the four-map colour comparison. Chain4
    // replaces the read-map selector, not the comparison operation (IBM2-84).
    palim_pvga1a_planar_datapath datapath (
        .clk(clk),.reset_n(reset_n),.read_load(read_load),.vram_read_data(mem_rsp_rdata),
        .cpu_write_data(req_wdata),.map_mask(map_mask),.address_plane_mask(address_mask),
        .selected_read_plane(saved_read_map),.set_reset(set_reset),
        .enable_set_reset(enable_set_reset),.color_compare(saved_compare),
        .color_care(saved_care),.data_rotate(data_rotate),.write_mode(graphics_mode[1:0]),
        .read_mode(saved_read_mode),.chain4(1'b0),.bit_mask(bit_mask),
        .latches(latches),.vram_write_data(write_data),.vram_write_mask(write_mask),
        .cpu_read_data(read_data)
    );
    always @(posedge clk) begin
        if(!reset_n) begin
            state<=IDLE;rsp_valid<=0;rsp_error<=0;rsp_rdata<=0;
            mem_write<=0;mem_addr<=0;mem_wdata<=0;mem_wmask<=0;
            saved_read_map<=0;saved_read_mode<=0;saved_compare<=0;saved_care<=0;
        end else begin
            rsp_valid<=0;
            if(req_valid && req_ready) begin
                if(!supported) begin
                    rsp_valid<=1;rsp_error<=1;rsp_rdata<=8'hff;
                end else begin
                    // Snapshot the calculated write and all read-side controls.
                    // Later register changes cannot alter a stalled transaction.
                    mem_write<=req_write;mem_addr<=decoded_addr;
                    mem_wdata<=write_data;mem_wmask<=req_write?write_mask:4'b0;
                    saved_read_map<=decoded_read_plane;saved_read_mode<=graphics_mode[3];
                    saved_compare<=color_compare;saved_care<=color_care;
                    state<=ISSUE;
                end
            end
            if(state==ISSUE && mem_ready) state<=WAIT_RESPONSE;
            // Also supports a response on the backend request acceptance edge.
            if(complete) begin
                state<=IDLE;rsp_valid<=1;rsp_error<=mem_rsp_error;
                rsp_rdata<=mem_rsp_error?8'hff:(mem_write?8'h00:read_data);
            end
        end
    end
endmodule
