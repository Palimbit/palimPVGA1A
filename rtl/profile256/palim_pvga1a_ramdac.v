// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Digital six-bit palette interface, following Brooktree Bt471/476/478 Rev.R
// pp.4-22..24. It does not identify the RAMDAC fitted to any particular board.
// Logical VGA ports; no analogue DAC, bus timing, overlays or power-on model.
// SHADOW=1: the palette memory has 256 more words, of which the host uses the
// low byte, through
// the CPU port in the clocks in which shadow_use is 1; the host raises it only
// when no palette request is being taken.
module palim_pvga1a_ramdac #(parameter SHADOW=0) (
    input wire clk,reset_n,req_valid,req_write,
    input wire [15:0] req_addr,
    input wire [7:0] req_wdata,pixel_index,
    output wire req_ready,
    output reg rsp_valid=0,rsp_error=0,
    output reg [7:0] rsp_rdata=0,
    output wire [17:0] pixel_rgb,
    input wire shadow_use,shadow_write,
    input wire [7:0] shadow_address,shadow_wdata,
    output wire [7:0] shadow_q
);
    reg [7:0] address=0,mask=0;
    reg [1:0] component=0;
    reg read_mode=0,prefetch=0;
    reg [17:0] rgb=0;
    reg [7:0] pending_data=0;
    wire accept=req_valid && req_ready;
    wire load_read=accept && req_write && req_addr==16'h03c7;
    wire commit=accept && req_write && req_addr==16'h03c9 && !read_mode && component==2;
    wire [7:0] ram_address=load_read?req_wdata:address;
    wire [17:0] ram_q;
    assign req_ready=reset_n && !prefetch;
    assign shadow_q=ram_q[7:0];
    generate if(SHADOW)begin:shared
        palim_pvga1a_palette_ram #(.EXTRA_WORDS(1)) palette(.clk(clk),.cpu_write(shadow_use?shadow_write:commit),
            .cpu_address(shadow_use?{1'b1,shadow_address}:{1'b0,ram_address}),
            .cpu_data({rgb[17:8],shadow_use?shadow_wdata:{rgb[7:6],req_wdata[5:0]}}),.cpu_q(ram_q),
            .pixel_address(pixel_index & mask),.pixel_q(pixel_rgb));
    end else begin:alone
        palim_pvga1a_palette_ram palette(.clk(clk),.cpu_write(commit),.cpu_address(ram_address),
            .cpu_data({rgb[17:6],req_wdata[5:0]}),.cpu_q(ram_q),
            .pixel_address(pixel_index & mask),.pixel_q(pixel_rgb));
    end endgenerate
    always @(posedge clk) begin
        if(!reset_n) begin
            address<=0;mask<=0;component<=0;read_mode<=0;prefetch<=0;rgb<=0;
            pending_data<=0;rsp_valid<=0;rsp_error<=0;rsp_rdata<=0;
        end else begin
            rsp_valid<=0;rsp_error<=0;rsp_rdata<=0;
            if(prefetch) begin
                rgb<=ram_q;prefetch<=0;rsp_valid<=1;rsp_rdata<=pending_data;
            end else if(accept) begin
                rsp_valid<=1;
                case(req_addr)
                    16'h03c6:if(req_write) mask<=req_wdata;else rsp_rdata<=mask;
                    16'h03c7:if(req_write) begin
                        address<=req_wdata+8'd1;component<=0;read_mode<=1;
                        prefetch<=1;pending_data<=0;rsp_valid<=0;
                    end else rsp_rdata<=read_mode?8'h03:8'h00;
                    16'h03c8:if(req_write) begin address<=req_wdata;component<=0;read_mode<=0;end
                        else rsp_rdata<=address;
                    16'h03c9:begin
                        if(req_write==read_mode) begin rsp_error<=1;rsp_rdata<=8'hff;end
                        else begin
                            component<=(component==2)?0:component+2'd1;
                            if(req_write) case(component)
                                0:rgb[17:12]<=req_wdata[5:0];
                                1:rgb[11:6]<=req_wdata[5:0];
                                2:address<=address+8'd1;
                                default:begin end
                            endcase
                            else case(component)
                                0:rsp_rdata<={2'b0,rgb[17:12]};
                                1:rsp_rdata<={2'b0,rgb[11:6]};
                                2:begin
                                    prefetch<=1;pending_data<={2'b0,rgb[5:0]};
                                    rsp_valid<=0;address<=address+8'd1;
                                end
                                default:begin end
                            endcase
                        end
                    end
                    default:begin rsp_error<=1;rsp_rdata<=8'hff;end
                endcase
            end
        end
    end
endmodule
