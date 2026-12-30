// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Explicit one-clock vertical-retrace-start event, never a level input.
// Defaults follow IBM VGA VSYNC/16 cursor, VSYNC/32 character blink.
// Those ratios are a VGA reference, not a measured PVGA1A implementation.
// Reset starts both visible; the reset phase is project policy.
// COUNT_BITS is the width of the two half-frame counters; the default 32
// holds any ratio, and a narrower one must hold the larger ratio minus one.
module palim_pvga1a_text_phase #(parameter CURSOR_HALF_FRAMES=8,CHARACTER_HALF_FRAMES=16,COUNT_BITS=32) (
    input wire pixel_ce,
    input wire clk,reset_n,retrace_start,
    output reg cursor_on=1,character_on=1
);
    // synthesis translate_off
    initial if(COUNT_BITS<32 && (CURSOR_HALF_FRAMES>(1<<COUNT_BITS) || CHARACTER_HALF_FRAMES>(1<<COUNT_BITS)))$fatal(1,"COUNT_BITS too small");
    // synthesis translate_on
    reg [COUNT_BITS-1:0] cursor_count=0,character_count=0;
    always @(posedge clk) if(!reset_n || pixel_ce) begin
        if(!reset_n) begin cursor_count<=0;character_count<=0;cursor_on<=1;character_on<=1;end
        else if(retrace_start) begin
            if(cursor_count==COUNT_BITS'(CURSOR_HALF_FRAMES-1)) begin cursor_count<=0;cursor_on<=!cursor_on;end
            else cursor_count<=cursor_count+1'b1;
            if(character_count==COUNT_BITS'(CHARACTER_HALF_FRAMES-1)) begin character_count<=0;character_on<=!character_on;end
            else character_count<=character_count+1'b1;
        end
    end
endmodule
