// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Four byte lanes: plane 0 in bits 7:0. No VRAM storage/address decode here.
// read_load must pulse only when a completed CPU VRAM read supplies all lanes.
// CPU writes never implicitly read VRAM or change the saved latches.
module palim_pvga1a_planar_datapath (
    input wire clk,reset_n,read_load,
    input wire [31:0] vram_read_data,
    input wire [7:0] cpu_write_data,
    input wire [3:0] map_mask,address_plane_mask,
    input wire [1:0] selected_read_plane,
    input wire [3:0] set_reset,enable_set_reset,color_compare,color_care,
    input wire [4:0] data_rotate,
    input wire [1:0] write_mode,
    input wire read_mode,chain4,
    input wire [7:0] bit_mask,
    output reg [31:0] latches=0,
    output reg [31:0] vram_write_data,
    output wire [3:0] vram_write_mask,
    output reg [7:0] cpu_read_data
);
    wire [2:0] rotate_count=data_rotate[2:0];
    wire [15:0] doubled={cpu_write_data,cpu_write_data};
    wire [7:0] rotated=doubled[rotate_count+:8];
    reg [7:0] source,operated,effective_mask;
    integer p,j;
    assign vram_write_mask=map_mask & address_plane_mask;
    always @(posedge clk) begin
        if(!reset_n) latches<=0;
        else if(read_load) latches<=vram_read_data;
    end
    always @* begin
        j=0;
        // The read result belongs to this completed read, not the old latches.
        cpu_read_data=vram_read_data[selected_read_plane*8+:8];
        if(read_mode && !chain4) begin
            cpu_read_data=8'hff;
            for(j=0;j<4;j=j+1)
                if(color_care[j])
                    cpu_read_data=cpu_read_data & ~(vram_read_data[j*8+:8]^{8{color_compare[j]}});
        end
        vram_write_data=0;source=0;operated=0;effective_mask=bit_mask;
        for(p=0;p<4;p=p+1) begin
            case(write_mode)
                0:source=enable_set_reset[p]?{8{set_reset[p]}}:rotated;
                2:source={8{cpu_write_data[p]}};
                3:source={8{set_reset[p]}};
                default:source=0;
            endcase
            case(data_rotate[4:3])
                0:operated=source;
                1:operated=source & latches[p*8+:8];
                2:operated=source | latches[p*8+:8];
                3:operated=source ^ latches[p*8+:8];
            endcase
            effective_mask=(write_mode==3)?(bit_mask & rotated):bit_mask;
            if(write_mode==1) vram_write_data[p*8+:8]=latches[p*8+:8];
            else vram_write_data[p*8+:8]=(operated & effective_mask) |
                                      (latches[p*8+:8] & ~effective_mask);
        end
    end
endmodule
