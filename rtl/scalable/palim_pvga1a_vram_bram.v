// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Capacity-parameterized derivative; see profiles.json and docs/memory-profiles.md.
// Optional block-RAM video memory; the controller does not require it.
// Four 32-bit banks give a CPU word port and an independent 128-bit video port.
// A same-quad CPU write stalls only that video request, avoiding undefined
// mixed-port read-during-write data. No reset/initialization of RAM payload.
// Compatibility SDRAM pins are inactive: VRAM never owns the system SDRAM.
module palim_pvga1a_vram_bram #(parameter integer MEMORY_BYTES=262144, parameter integer ADDR_BITS=$clog2(MEMORY_BYTES/4),parameter [23:0] BASE_WORD=0) (
 input wire clk,reset_n,initialized,output wire bridge_idle,
 input wire cpu_valid,cpu_write,input wire [ADDR_BITS-1:0] cpu_addr,
 input wire [31:0] cpu_wdata,input wire [3:0] cpu_wmask,
 output wire cpu_ready,cpu_rsp_error,output reg cpu_rsp_valid=0,
 output wire [31:0] cpu_rsp_rdata,
 input wire video_valid,video_reserved,input wire [ADDR_BITS-1:0] video_addr,
 output wire video_ready,output reg video_rsp_valid=0,
 output wire [127:0] video_rsp_rdata,
 output wire video_word_valid,output wire [1:0] video_word_index,
 output wire [31:0] video_word_data,
 output wire request,write,output wire [23:0] word_address,
 output wire [15:0] write_data,output wire [1:0] byte_mask,
 input wire ready,done,read_valid,input wire [2:0] read_index,
 input wire read_quad_valid,input wire [127:0] read_quad_data,
 input wire [15:0] read_data
);
 generate if ((MEMORY_BYTES!=262144 && MEMORY_BYTES!=524288 && MEMORY_BYTES!=1048576) ||
   ADDR_BITS!=$clog2(MEMORY_BYTES/4)) begin:invalid_profile
   PVGA_UNSUPPORTED_MEMORY_PROFILE invalid_configuration();
 end endgenerate
 assign cpu_ready=reset_n && initialized && !cpu_rsp_valid;
 wire cpu_accept=cpu_valid && cpu_ready;
 wire collision=cpu_accept && cpu_write && cpu_addr[ADDR_BITS-1:2]==video_addr[ADDR_BITS-1:2];
 assign video_ready=reset_n && initialized && !video_rsp_valid && video_addr[1:0]==0 && !collision;
 wire video_accept=video_valid && video_ready;
 reg [1:0] cpu_bank=0;reg was_write=0;
 wire [31:0] cpu_q[0:3];
 assign cpu_rsp_rdata=was_write?32'b0:cpu_q[cpu_bank];
 assign cpu_rsp_error=1'b0;
 assign bridge_idle=!cpu_rsp_valid && !video_rsp_valid;
 assign request=1'b0;assign write=1'b0;assign word_address=0;
 assign write_data=0;assign byte_mask=0;
 assign video_word_valid=0;assign video_word_index=0;assign video_word_data=0;
 genvar bank,lane;
 generate for(bank=0;bank<4;bank=bank+1)begin:banks
  for(lane=0;lane<4;lane=lane+1)begin:bytes
   palim_pvga1a_vram_bram_byte #(.ROW_BITS(ADDR_BITS-2)) mem(.clk(clk),.we_a(cpu_accept && cpu_write && cpu_addr[1:0]==bank && cpu_wmask[lane]),
    .addr_a(cpu_addr[ADDR_BITS-1:2]),.data_a(cpu_wdata[lane*8+:8]),.q_a(cpu_q[bank][lane*8+:8]),
    .en_b(video_accept),.we_b(1'b0),.addr_b(video_addr[ADDR_BITS-1:2]),.data_b(8'b0),.q_b(video_rsp_rdata[bank*32+lane*8+:8]));
  end
 end endgenerate
 always @(posedge clk)begin
  if(!reset_n)begin cpu_rsp_valid<=0;video_rsp_valid<=0;cpu_bank<=0;was_write<=0;end
  else begin
   cpu_rsp_valid<=cpu_accept;video_rsp_valid<=video_accept;
   if(cpu_accept)begin cpu_bank<=cpu_addr[1:0];was_write<=cpu_write;end
  end
 end
endmodule

// Keep both read/write ports in this inference boundary. The caller ties
// port B writes off. Quartus recognizes one BIDIR_DUAL_PORT M10K array, rather
// than replicating a one-write/two-read array or expanding byte enables to flops.
module palim_pvga1a_vram_bram_byte #(parameter ROW_BITS=14) (input wire clk,we_a,en_b,we_b,input wire [ROW_BITS-1:0] addr_a,addr_b,
 input wire [7:0] data_a,data_b,output reg [7:0] q_a,q_b);
 (* ramstyle="M10K, no_rw_check" *) reg [7:0] words[0:(1<<ROW_BITS)-1];
 always @(posedge clk)begin
  if(we_a)words[addr_a]<=data_a;
  q_a<=words[addr_a];
 end
 always @(posedge clk)begin
  if(en_b)begin
   if(we_b)words[addr_b]<=data_b;
   q_b<=words[addr_b];
  end
 end
endmodule
