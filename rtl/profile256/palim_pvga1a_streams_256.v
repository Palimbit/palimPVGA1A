// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// PVGA1A 19-68, IBM VGA 2-22: GC05[6] loads a stream sampled twice
// for eight-bit DAC indices. This adapter orders bytes map0..3 in each
// word, high nibble then low; quad transport/latch phase are FPGA contracts.
module palim_pvga1a_streams_256 (
    input wire pixel_ce,
    input wire [127:0] quad,input wire [6:0] graphics_mode,
    output wire [127:0] streams,output wire config_supported
);
    assign config_supported=graphics_mode[6]; // Bit5 has no effect here.
    genvar w,m,p;
    generate for(w=0;w<4;w=w+1)begin:word_order
        for(m=0;m<4;m=m+1)begin:map_order
            for(p=0;p<4;p=p+1)begin:bit_order
                assign streams[p*32+31-w*8-m*2]=config_supported?quad[w*32+m*8+4+p]:1'b0;
                assign streams[p*32+30-w*8-m*2]=config_supported?quad[w*32+m*8+p]:1'b0;
            end
        end
    end endgenerate
endmodule
