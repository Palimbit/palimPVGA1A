// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// VGA-mode register semantics, PVGA1A section 7.3 (pp. 19-55..63).
// PR3 groups0..4 per pp.19-91/92. No 6845/light-pen aliases,
// PR3[4:2] address/value extensions or running timing engine.
// Reset/reserved reads/unsupported-access errors are project policies.
// SHADOW_READ=1: a read of a data register answers 00; the value is supplied
// by a copy that the host keeps outside this module.
module palim_pvga1a_crtc_regs #(parameter SHADOW_READ=0) (
    input wire clk,reset_n,color_io,req_valid,req_write,
    input wire [15:0] req_addr,
    input wire [7:0] req_wdata,
    input wire [7:0] pr3,
    output wire req_ready,
    output reg rsp_valid=0,rsp_error=0,
    output reg [7:0] rsp_rdata=0,
    output wire [199:0] crtc_config,
    // shadow_state: [4:0] the index, [12:5] the bits of the indexed register
    // that a write may change now.
    output wire [12:0] shadow_state
);
    reg [4:0] index=0;
    reg [7:0] registers[0:24];
    integer i;
    initial begin
        for(i=0;i<25;i=i+1) registers[i]=0;
    end
    wire index_port=req_addr==(color_io?16'h03d4:16'h03b4);
    wire data_port=req_addr==(color_io?16'h03d5:16'h03b5);
    assign req_ready=reset_n;
    genvar n;
    generate for(n=0;n<25;n=n+1) begin: config_bytes
        assign crtc_config[n*8+:8]=registers[n];
    end endgenerate
    function [7:0] writable_mask(input [4:0] address);
        begin
            case(address)
                5'h03,5'h08,5'h0b,5'h14:writable_mask=8'h7f;
                5'h0a:writable_mask=8'h3f;
                5'h17:writable_mask=8'hef;
                default:writable_mask=8'hff;
            endcase
        end
    endfunction
    // Per-bit enables preserve untouched bits in mixed-purpose registers.
    // CRT11[7] remains writable; PR3 locks survive clearing that VGA lock.
    reg [7:0] allowed;
    always @* begin
        allowed=writable_mask(index);
        case(index)
            0,1,2,3,4,5:if(pr3[5] || registers[17][7])allowed=0;
            6:if(pr3[0] || registers[17][7])allowed=0;
            7:begin
                if(!pr3[1] && registers[17][7])allowed=allowed & 8'hbd;
                if(pr3[0] || registers[17][7])allowed=allowed & 8'h52;
                // CRT07[4] line-compare overflow is always writable.
            end
            9:if(pr3[0])allowed=allowed & 8'hdf;
            16,21,22:if(pr3[0])allowed=0;
            17:if(pr3[0])allowed=allowed & 8'hf0;
            23:if(pr3[5])allowed=allowed & 8'hfb;
            default:begin end
        endcase
    end
    assign shadow_state={allowed,index};
    always @(posedge clk) begin
        if(!reset_n) begin
            index<=0;rsp_valid<=0;rsp_error<=0;rsp_rdata<=0;
            for(i=0;i<25;i=i+1) registers[i]<=0;
        end else begin
            rsp_valid<=req_valid;rsp_error<=0;rsp_rdata<=0;
            if(req_valid) begin
                if(index_port) begin
                    // An address with a reserved bit at 1 names no register: 1Fh, as
                    // no register has it.
                    if(req_write) index<=|req_wdata[7:5]?5'h1f:req_wdata[4:0];
                    else rsp_rdata<={3'b0,index};
                end else if(data_port && index<=24) begin
                    if(req_write) begin
                        registers[index]<=(registers[index] & ~allowed) | (req_wdata & allowed);
                    end else rsp_rdata<=SHADOW_READ?8'h00:registers[index];
                end else begin rsp_error<=1;rsp_rdata<=8'hff;end
            end
        end
    end
endmodule
