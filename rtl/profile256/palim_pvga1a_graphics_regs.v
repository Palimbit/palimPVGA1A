// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Standard graphics register bank, PVGA1A section 7.4, pp. 19-64..71.
// Paradise extensions 9..15 are deliberately reported as unimplemented.
// SHADOW_READ=1: a read of a data register answers 00; the value is supplied
// by a copy that the host keeps outside this module.
module palim_pvga1a_graphics_regs #(parameter SHADOW_READ=0) (
    input wire clk, reset_n, req_valid, req_write,
    input wire [15:0] req_addr,
    input wire [7:0] req_wdata,
    output wire req_ready,
    output reg rsp_valid=0, rsp_error=0,
    output reg [7:0] rsp_rdata=0,
    output reg [3:0] set_reset=0,
    output reg [3:0] enable_set_reset=0,
    output reg [3:0] color_compare=0,
    output reg [4:0] data_rotate=0,
    output reg [1:0] read_map=0,
    output reg [6:0] graphics_mode=0,
    output reg [3:0] miscellaneous=0,
    output reg [3:0] color_care=0,
    output reg [7:0] bit_mask=0
);
    reg [3:0] index=0;
    assign req_ready=reset_n;
    always @(posedge clk) begin
        if(!reset_n) begin
            index<=0;rsp_valid<=0;rsp_error<=0;rsp_rdata<=0;
            set_reset<=0;
            enable_set_reset<=0;
            color_compare<=0;
            data_rotate<=0;
            read_map<=0;
            graphics_mode<=0;
            miscellaneous<=0;
            color_care<=0;
            bit_mask<=0;
        end else begin
            rsp_valid<=req_valid;rsp_error<=0;rsp_rdata<=0;
            if(req_valid) begin
                case(req_addr)
                    16'h03ce:begin
                        if(req_write) index<=req_wdata[3:0];
                        else rsp_rdata<={4'b0,index};
                    end
                    16'h03cf:begin
                        if(index<=8) begin
                            if(req_write) case(index)
                                0:set_reset<=req_wdata[3:0]&4'hf;
                                1:enable_set_reset<=req_wdata[3:0]&4'hf;
                                2:color_compare<=req_wdata[3:0]&4'hf;
                                3:data_rotate<=req_wdata[4:0]&5'h1f;
                                4:read_map<=req_wdata[1:0]&2'h3;
                                5:graphics_mode<=req_wdata[6:0]&7'h7b;
                                6:miscellaneous<=req_wdata[3:0]&4'hf;
                                7:color_care<=req_wdata[3:0]&4'hf;
                                8:bit_mask<=req_wdata[7:0]&8'hff;
                                default:begin end
                            endcase
                            else if(!SHADOW_READ) case(index)
                                0:rsp_rdata<=set_reset;
                                1:rsp_rdata<=enable_set_reset;
                                2:rsp_rdata<=color_compare;
                                3:rsp_rdata<=data_rotate;
                                4:rsp_rdata<=read_map;
                                5:rsp_rdata<=graphics_mode;
                                6:rsp_rdata<=miscellaneous;
                                7:rsp_rdata<=color_care;
                                8:rsp_rdata<=bit_mask;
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
