// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Implementation from PVGA1A datasheet section 7.2, pp. 19-50..54.
// This is a register block, not the pixel sequencer or a complete PVGA1A.
// Reset defaults / reserved-bit reads / errors are explicit project policies.
// SHADOW_READ=1: a read of a data register answers 00; the value is supplied
// by a copy that the host keeps outside this module.
module palim_pvga1a_sequencer_regs #(parameter SHADOW_READ=0) (
    input wire clk, reset_n,
    input wire req_valid, req_write,
    input wire [15:0] req_addr,
    input wire [7:0] req_wdata,
    output wire req_ready,
    output reg rsp_valid=0, rsp_error=0,
    output reg [7:0] rsp_rdata=0,
    output reg [1:0] reset_control=0,
    output reg [5:0] clocking_mode=0,
    output reg [3:0] map_mask=0,
    output reg [5:0] character_map=0,
    output reg [3:0] memory_mode=0,
    output wire [15:0] font_a_offset, font_b_offset,
    // shadow_state: the index.
    output wire [2:0] shadow_state
);
    reg [2:0] index=0;
    assign req_ready=reset_n;
    assign shadow_state=index;
    // Logical map 0,1,2,3,4,5,6,7 -> 8 KiB block 0,2,4,6,1,3,5,7.
    // Actual font plane is selected later by PR2/attribute logic.
    assign font_a_offset={character_map[3:2],character_map[5],13'b0};
    assign font_b_offset={character_map[1:0],character_map[4],13'b0};
    always @(posedge clk) begin
        if(!reset_n) begin
            index<=0;reset_control<=0;clocking_mode<=0;map_mask<=0;
            character_map<=0;memory_mode<=0;
            rsp_valid<=0;rsp_error<=0;rsp_rdata<=0;
        end else begin
            rsp_valid<=req_valid;
            rsp_error<=0;rsp_rdata<=0;
            if(req_valid) begin
                case(req_addr)
                    16'h03c4: begin
                        if(req_write) index<=req_wdata[2:0];
                        else rsp_rdata<={5'b0,index};
                    end
                    16'h03c5: begin
                        if(index<=4) begin
                            if(req_write) case(index)
                                0:reset_control<=req_wdata[1:0];
                                1:clocking_mode<=req_wdata[5:0]&6'h3d;
                                2:map_mask<=req_wdata[3:0];
                                3:character_map<=req_wdata[5:0];
                                4:memory_mode<=req_wdata[3:0]&4'he;
                                default:begin end
                            endcase
                            else if(!SHADOW_READ) case(index)
                                0:rsp_rdata<={6'b0,reset_control};
                                1:rsp_rdata<={2'b0,clocking_mode};
                                2:rsp_rdata<={4'b0,map_mask};
                                3:rsp_rdata<={2'b0,character_map};
                                4:rsp_rdata<={4'b0,memory_mode};
                                default:rsp_rdata<=0;
                            endcase
                        end else begin rsp_error<=1;rsp_rdata<=8'hff;end
                    end
                    default:begin rsp_error<=1;rsp_rdata<=8'hff;end
                endcase
            end
        end
    end
endmodule
