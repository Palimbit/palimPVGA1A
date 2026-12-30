// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// PR0A/B address offset, PVGA1A 19-84, 19-85 and 19-88.
// This is the address BEFORE byte/word/dword and plane/lane normalization.
// Admit the windows that start at A0000 (19-70), 64 KiB and 128 KiB, and PR1
// VGA mapping. In the 128 KiB window address bit 16 enters the page sum, and
// bit 15 selects PR0A or PR0B in both halves (19-85), a reading: the sheet
// gives the two 32 KiB windows for A0000-AFFFF only.
// The offset counts 4 KiB pages from the start of the window: A0000h is
// video address 0 plus the offset. The page sum of window bits A16:12 and
// the offset forms bits 19:12 of the 20-bit video address, carry included.
// SEVEN_BIT_OFFSET=1 admits PR0A/B bit 6 (seven bits drawn on 19-85, a six
// bit offset in the prose of 19-84) and a page sum that carries into bit 19.
// The provisional output still reports both cases; the default 0 rejects them.
module palim_pvga1a_pr0_address #(parameter SEVEN_BIT_OFFSET=0) (
    input wire [19:0] cpu_addr,
    input wire [1:0] gc_memory_map,
    input wire [6:0] pr0a, pr0b,
    input wire [7:0] pr1,
    output wire window_hit,
    output wire candidate_valid, supported,
    output wire bank_b,
    output wire [6:0] selected_offset,
    output wire [19:0] modified_addr,
    output wire page_wrap, provisional
);
    assign window_hit=gc_memory_map==0 ? cpu_addr[19:17]==3'b101 :
                      gc_memory_map==1 ? cpu_addr[19:16]==4'ha :
                      gc_memory_map==2 ? cpu_addr[19:15]==5'b10110 :
                                        cpu_addr[19:15]==5'b10111;
    assign candidate_valid=window_hit && !gc_memory_map[1] && pr1[5:4]==0;
    // Choose using the ORIGINAL system address; a bank addition may change A15.
    assign bank_b=candidate_valid && pr1[3] && !cpu_addr[15];
    assign selected_offset=candidate_valid ? (bank_b ? pr0b : pr0a) : 7'b0;
    wire [7:0] page_sum={3'b0,cpu_addr[16:12]}+{1'b0,selected_offset};
    assign modified_addr=candidate_valid ?
        {page_sum[7:0],cpu_addr[11:0]} : cpu_addr;
    // The sum reaches video address bit 19 (above 512 KiB).
    assign page_wrap=candidate_valid && page_sum[7];
    // The field is 7-bit in the diagram but called 6-bit in the prose.
    // Do not let a future backend silently consume the ambiguous cases.
    assign provisional=candidate_valid && (selected_offset[6] || page_wrap);
    assign supported=candidate_valid && (SEVEN_BIT_OFFSET!=0 || !provisional);
endmodule
