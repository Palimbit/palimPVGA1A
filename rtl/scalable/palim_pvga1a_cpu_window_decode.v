// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Capacity-parameterized derivative; see profiles.json and docs/memory-profiles.md.
`timescale 1ns/1ps
// Compose Paradise A-window banking with VGA B0000/B8000 apertures.
// BIOS text profile is 256 KiB, no PR bank relocation of B, no chain4. B offset
// is relative to its 32 KiB aperture; normalized odd/even pairs share an even
// quad index. This is the FPGA planar storage contract, not MA pins.
// PR1_ADDRESSING_ONLY=1 (MEMORY_BYTES=1048576 only): PR1[7:6] programs the
// chip address tables and does not describe the installed DRAM (PVGA1A 19-86,
// 19-89). The B aperture then accepts every PR1[7:6]; its plane address does
// not depend on the organization. A backend that models a smaller DRAM leaves
// the upper plane address bits unconnected. The default 0 changes nothing.
module palim_pvga1a_cpu_window_decode #(parameter integer MEMORY_BYTES=262144, parameter integer ADDR_BITS=$clog2(MEMORY_BYTES/4),parameter PR0_SEVEN_BIT_OFFSET=0,parameter PR1_ADDRESSING_ONLY=0) (
 input wire[19:0]cpu_addr,input wire[3:0]memory_mode,input wire[6:0]graphics_mode,
 input wire[3:0]miscellaneous,input wire[1:0]read_map,input wire odd_even_page,
 input wire[6:0]pr0a,pr0b,input wire[7:0]pr1,
 output wire window_hit,supported,bank_b,page_wrap,provisional,
 output wire[19:0]modified_addr,output wire[1:0]cpu_address_mode,
 output wire[17:0]cpu_ma,output wire[ADDR_BITS-1:0]plane_addr,
 output wire[3:0]address_plane_mask,output wire[1:0]selected_read_plane
);
 wire aw,asupported,ab,ap,aprovisional;wire[19:0]am;wire[1:0]ac;
 wire[17:0]ama;wire[ADDR_BITS-1:0]aa;wire[3:0]amask;wire[1:0]ar;
 palim_pvga1a_cpu_decode #(.MEMORY_BYTES(MEMORY_BYTES),.ADDR_BITS(ADDR_BITS),.PR0_SEVEN_BIT_OFFSET(PR0_SEVEN_BIT_OFFSET)) a_decode(.cpu_addr(cpu_addr),.memory_mode(memory_mode),.graphics_mode(graphics_mode),.miscellaneous(miscellaneous),.read_map(read_map),.odd_even_page(odd_even_page),
 .pr0a(pr0a),.pr0b(pr0b),.pr1(pr1),.window_hit(aw),.supported(asupported),.bank_b(ab),.page_wrap(ap),.provisional(aprovisional),.modified_addr(am),.cpu_address_mode(ac),.cpu_ma(ama),.plane_addr(aa),.address_plane_mask(amask),.selected_read_plane(ar));
 wire b_window=(miscellaneous[3:2]==2 && cpu_addr[19:15]==5'b10110) || (miscellaneous[3:2]==3 && cpu_addr[19:15]==5'b10111);
 wire b_supported=b_window && memory_mode[1] && !memory_mode[3] && (PR1_ADDRESSING_ONLY!=0 || pr1[7:6]==0) && pr1[5:4]==0 &&
  pr0a==0 && pr0b==0 && (!miscellaneous[1] || odd_even_page);
 wire[15:0]b_addr=miscellaneous[1]?{1'b0,cpu_addr[14:1],1'b0}:{1'b0,cpu_addr[14:0]};
 assign window_hit=aw;assign supported=b_window?b_supported:asupported;
 assign bank_b=b_window?0:ab;assign page_wrap=b_window?0:ap;assign provisional=b_window?0:aprovisional;
 assign modified_addr=b_window?{5'b0,cpu_addr[14:0]}:am;
 assign cpu_address_mode=b_window?(miscellaneous[1]?2'd1:2'd0):ac;
 assign cpu_ma=b_window?{2'b0,b_addr}:ama;
 assign plane_addr=b_window?ADDR_BITS'(b_addr):aa;
 assign address_plane_mask=b_window?(memory_mode[2]?4'hf:(cpu_addr[0]?4'ha:4'h5)):amask;
 assign selected_read_plane=b_window?(graphics_mode[4]?{read_map[1],cpu_addr[0]}:read_map):ar;
endmodule
