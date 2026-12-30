// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Actual optional native MiSTer block-RAM backend; no system SDRAM access.
module palim_pvga1a_video_memory(
 input wire clk,reset_n,inject_memory_error,output wire bridge_idle,
 input wire backend_valid,backend_write,input wire [15:0] backend_addr,
 input wire [31:0] backend_wdata,input wire [3:0] backend_mask,
 output wire backend_ready,backend_rsp,backend_error,output wire [31:0] backend_rdata,
 input wire video_valid,video_reserved,input wire [15:0] video_addr,
 output wire video_ready,video_rsp,output wire [127:0] video_data
);
 wire memory_error,request;
 assign backend_error=memory_error || backend_rsp && inject_memory_error;
 palim_pvga1a_vram_bram vram(.clk(clk),.reset_n(reset_n),.initialized(1'b1),.bridge_idle(bridge_idle),
  .cpu_valid(backend_valid),.cpu_write(backend_write),.cpu_addr(backend_addr),.cpu_wdata(backend_wdata),.cpu_wmask(backend_mask),
  .cpu_ready(backend_ready),.cpu_rsp_valid(backend_rsp),.cpu_rsp_error(memory_error),.cpu_rsp_rdata(backend_rdata),
  .video_valid(video_valid),.video_reserved(video_reserved),.video_addr(video_addr),.video_ready(video_ready),
  .video_rsp_valid(video_rsp),.video_rsp_rdata(video_data),.video_word_valid(),.video_word_index(),.video_word_data(),
  .request(request),.write(),.word_address(),.write_data(),.byte_mask(),
  .read_quad_valid(1'b0),.read_quad_data(128'b0),.ready(1'b0),.done(1'b0),.read_valid(1'b0),.read_index(3'd0),.read_data(16'b0));
 always @(posedge clk)if(reset_n && (request || memory_error))$fatal(1,"BRAM backend attempted system SDRAM or faulted");
endmodule
