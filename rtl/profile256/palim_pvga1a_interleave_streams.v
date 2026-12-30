// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// PVGA1A 19-68: GC05[5] sends even bits to even serializers, odd to odd;
// GC05[6] selects a separate 256-colour path, not implemented here.
// Each input word contains one byte per map, map0 in bits7:0.
// The adapter emits map0/map2 pairs then map1/map3 pairs, MSB pair first.
// Four input words become 32 dots. No native DRAM timing claim.
module palim_pvga1a_interleave_streams (
    input wire pixel_ce,
    input wire [127:0] quad,input wire [6:0] graphics_mode,
    output wire [127:0] streams,output wire config_supported
);
    assign config_supported=!graphics_mode[6];
    genvar word_index,plane,dot;
    generate for(word_index=0;word_index<4;word_index=word_index+1)begin:word_stream
        for(plane=0;plane<4;plane=plane+1)begin:plane_stream
            for(dot=0;dot<8;dot=dot+1)begin:dot_stream
                localparam MAP=(plane/2)*2+dot/4;
                localparam BIT=6-2*(dot%4)+(plane%2);
                assign streams[plane*32+31-word_index*8-dot]=config_supported?
                    (graphics_mode[5]?quad[word_index*32+MAP*8+BIT]:
                     quad[word_index*32+plane*8+7-dot]):1'b0;
            end
        end
    end endgenerate
endmodule
