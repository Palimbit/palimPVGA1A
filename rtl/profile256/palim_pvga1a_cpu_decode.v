// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// CPU address adapter. CPU format follows SEQ04[3]/GC06[1], independent
// of CRT format and GC05 video shift controls (PVGA1A 19-54,68,70,87/88).
// This normalized storage contract is restricted to the 256 KiB backend.
// MA is diagnostic chip-table wiring; plane_addr is NOT a physical MA pin bus.
// PR1_ADDRESSING_ONLY=1: PR1[7:6] programs the chip address tables and does
// not describe the installed DRAM (PVGA1A 19-86: 256 KiB uses 64Kx4 devices
// with MA8 unused). All PR1 organizations are decoded; the 16-bit plane
// address aliases the unconnected upper bits. The default 0 rejects PR1=1x.
// PR0_SEVEN_BIT_OFFSET is passed to the PR0A/B adapter.
module palim_pvga1a_cpu_decode #(parameter PR1_ADDRESSING_ONLY=0,parameter PR0_SEVEN_BIT_OFFSET=0) (
    input wire [19:0] cpu_addr,
    input wire [3:0] memory_mode,
    input wire [6:0] graphics_mode,
    input wire [3:0] miscellaneous,
    input wire [1:0] read_map,
    input wire odd_even_page,
    input wire [6:0] pr0a, pr0b,
    input wire [7:0] pr1,
    output wire window_hit, supported, bank_b, page_wrap, provisional,
    output wire [19:0] modified_addr,
    output wire [1:0] cpu_address_mode,
    output wire [17:0] cpu_ma,
    output wire [15:0] plane_addr,
    output wire [3:0] address_plane_mask,
    output wire [1:0] selected_read_plane
);
    wire address_supported, ma_supported;
    // Mixed chain4/GC6 odd-even chaining is deliberately unqualified.
    wire profile_supported=memory_mode[1] &&
        !(memory_mode[3] && miscellaneous[1]) &&
        (!miscellaneous[1] || !odd_even_page);
    assign cpu_address_mode=memory_mode[3] ? 2'd2 :
        (miscellaneous[1] ? 2'd1 : 2'd0);
    palim_pvga1a_pr0_address #(.SEVEN_BIT_OFFSET(PR0_SEVEN_BIT_OFFSET)) bank_address (
        .cpu_addr(cpu_addr),.gc_memory_map(miscellaneous[3:2]),
        .pr0a(pr0a),.pr0b(pr0b),.pr1(pr1),.window_hit(window_hit),
        .candidate_valid(),.supported(address_supported),.bank_b(bank_b),
        .selected_offset(),.modified_addr(modified_addr),
        .page_wrap(page_wrap),.provisional(provisional)
    );
    palim_pvga1a_memory_address #(.MEMORY_BYTES(PR1_ADDRESSING_ONLY?1048576:262144)) logical_address (
        .modified_addr(modified_addr),
        .host_address_supported(address_supported && profile_supported),
        .cpu_address_mode(cpu_address_mode),.pr1_high(pr1[7:6]),
        .gc_memory_map(miscellaneous[3:2]),.misc_output_bit5(odd_even_page),
        .counter_address(18'd0),.row_scan(5'd0),
        .underline_location(7'd0),.mode_control(8'd0),
        .cpu_supported(ma_supported),.cpu_ma(cpu_ma),
        .crtc_supported(),.crtc_ma(),.cpu_bank64(),.crtc_bank64(),
        .plane_address_bits(),.plane_bytes()
    );
    assign supported=ma_supported;
    // Normalized 256 KiB backend layout: each 32-bit word
    // contains one byte from each plane. Word mode suppresses the page bit,
    // except in the 128 KiB window, where MA0 is address bit 16 (19-87);
    // chain4 uses original A1:A0 as lane and {MA1:0,MA15:2} as the word index.
    // MA1:0 are the bank bits A17:16 with PR1=01/10 and A19:18 with PR1=11
    // (19-87/88); with PR1=00 they repeat A15:14 and are left out.
    wire [1:0] chain4_bank=pr1[7:6]==0 ? 2'b0 : cpu_ma[1:0];
    wire [15:0] normalized_addr=cpu_address_mode==2 ? {chain4_bank,cpu_ma[15:2]} :
        (cpu_address_mode==1 ? {cpu_ma[15:1],miscellaneous[3:2]==0 && cpu_ma[0]} : cpu_ma[15:0]);
    wire [3:0] plane_mask=memory_mode[3] ? (4'b0001<<cpu_addr[1:0]) :
        (memory_mode[2] ? 4'hf : (cpu_addr[0] ? 4'ha : 4'h5));
    wire [1:0] read_plane=memory_mode[3] ? cpu_addr[1:0] :
        (graphics_mode[4] ? {read_map[1],cpu_addr[0]} : read_map);
    assign plane_addr=supported ? normalized_addr : 16'd0;
    assign address_plane_mask=supported ? plane_mask : 4'd0;
    assign selected_read_plane=supported ? read_plane : 2'd0;
endmodule
