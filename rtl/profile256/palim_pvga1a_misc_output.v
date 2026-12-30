// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// PVGA1A general register subset: Miscellaneous Output only (pp. 19-46/47).
// Input Status 0 at the SAME 03C2 port on reads is not implemented here.
// SHADOW_READ=1: a read of a data register answers 00; the value is supplied
// by a copy that the host keeps outside this module.
module palim_pvga1a_misc_output #(parameter SHADOW_READ=0) (
    input wire clk,reset_n,req_valid,req_write,
    input wire [15:0] req_addr,
    input wire [7:0] req_wdata,
    input wire [7:0] pr3,
    output wire req_ready,
    output reg rsp_valid=0,rsp_error=0,
    output reg [7:0] rsp_rdata=0,
    output reg [7:0] miscellaneous_output=0
);
    // PR3[7:6] protect stored VSYNC/HSYNC polarity, not the whole byte.
    // Live pin polarity still belongs to the downstream timing engine.
    wire [7:0] allowed={~pr3[7:6],6'b101111};
    assign req_ready=reset_n;
    always @(posedge clk) begin
        if(!reset_n) begin
            miscellaneous_output<=0;rsp_valid<=0;rsp_error<=0;rsp_rdata<=0;
        end else begin
            rsp_valid<=req_valid;rsp_error<=0;rsp_rdata<=0;
            if(req_valid) begin
                if(req_addr==16'h03c2 && req_write)
                    miscellaneous_output<=(miscellaneous_output & ~allowed) | (req_wdata & allowed);
                else if(req_addr==16'h03cc && !req_write)
                    rsp_rdata<=SHADOW_READ?8'h00:miscellaneous_output;
                else begin rsp_error<=1;rsp_rdata<=8'hff;end
            end
        end
    end
endmodule
