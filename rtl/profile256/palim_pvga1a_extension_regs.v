// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Indexed GC frontend, PVGA1A datasheet section 8, pp.19-84..95.
// Storage/control outputs only: PR effects on memory/CRTC/video are not wired here.
// Reset inputs are already decoded register bits, not electrical MD pin levels.
// POWER_ON_PR5_STATUS is the configuration value of the PR5 status bits. A
// board with static straps sets it equal to reset_pr5_status so that the
// initial and reset values agree and synthesis can keep constants.
// LOCKED_PR_READABLE=1: while the extensions are locked, PR0A..PR4 reads
// return the stored byte and only writes are refused (video ROMs read PR2
// before unlocking). The default 0 answers locked reads with an error and FF.
// SHADOW_READ=1: a read of a data register other than PR5 answers 00; the value
// is supplied by a copy that the host keeps outside this module.
module palim_pvga1a_extension_regs #(parameter [3:0] POWER_ON_PR5_STATUS=0,parameter LOCKED_PR_READABLE=0,parameter SHADOW_READ=0) (
    input wire clk, reset_n, req_valid, req_write,
    input wire [15:0] req_addr,
    input wire [7:0] req_wdata,
    input wire [1:0] reset_pr1_low,
    input wire [3:0] reset_pr5_status,
    output wire req_ready, rsp_valid, rsp_error,
    output wire [7:0] rsp_rdata,
    output wire [3:0] set_reset, enable_set_reset, color_compare,
    output wire [4:0] data_rotate,
    output wire [1:0] read_map,
    output wire [6:0] graphics_mode,
    output wire [3:0] miscellaneous, color_care,
    output wire [7:0] bit_mask,
    output reg [6:0] pr0a=0, pr0b=0,
    output reg [7:0] pr1=0, pr2=0, pr3=0, pr4=0,
    output wire [7:0] pr5,
    output wire unlocked,
    // shadow_state: the index.
    output wire [3:0] shadow_state
);
    reg [3:0] index=0;
    reg [2:0] key=0;
    reg [3:0] status_bits=POWER_ON_PR5_STATUS;
    reg ext_valid=0, ext_error=0;
    reg [7:0] ext_data=0;
    wire extension=req_addr==16'h03cf && index>=9;
    wire std_valid, std_error;
    wire [7:0] std_data;
    // Upper PR5 bits are read-only. Decode the writable key field, not straps.
    assign unlocked=key==3'b101;
    assign shadow_state=index;
    assign pr5={status_bits,1'b0,key};
    assign req_ready=reset_n;
    assign rsp_valid=std_valid|ext_valid;
    assign rsp_error=ext_valid ? ext_error : std_error;
    assign rsp_rdata=ext_valid ? ext_data : std_data;
    palim_pvga1a_graphics_regs #(.SHADOW_READ(SHADOW_READ)) standard_regs (
        .clk(clk),.reset_n(reset_n),.req_valid(req_valid && !extension),
        .req_write(req_write),.req_addr(req_addr),.req_wdata(req_wdata),
        .req_ready(),.rsp_valid(std_valid),.rsp_error(std_error),.rsp_rdata(std_data),
        .set_reset(set_reset),.enable_set_reset(enable_set_reset),
        .color_compare(color_compare),.data_rotate(data_rotate),.read_map(read_map),
        .graphics_mode(graphics_mode),.miscellaneous(miscellaneous),
        .color_care(color_care),.bit_mask(bit_mask)
    );
    always @(posedge clk) begin
        if(!reset_n) begin
            index<=0; key<=0; status_bits<=reset_pr5_status;
            pr0a<=0;pr0b<=0;pr1<={6'b0,reset_pr1_low};
            pr2<=0;pr3<=0;pr4<=0;
            ext_valid<=0;ext_error<=0;ext_data<=0;
        end else begin
            ext_valid<=req_valid && extension;ext_error<=0;ext_data<=0;
            if(req_valid && req_write && req_addr==16'h03ce)
                index<=req_wdata[3:0];
            if(req_valid && extension) begin
                if(index==15) begin
                    if(req_write) key<=req_wdata[2:0];
                    else ext_data<=pr5;
                end else if(!unlocked && (req_write || LOCKED_PR_READABLE==0)) begin
                    // Diagnostic adapter policy. No claim about locked chip bus data.
                    // With LOCKED_PR_READABLE a locked write keeps the previous value.
                    ext_error<=1;ext_data<=8'hff;
                end else if(req_write) begin
                    case(index)
                        9:pr0a<=req_wdata[6:0];
                        10:pr0b<=req_wdata[6:0];
                        11:pr1<=req_wdata;
                        12:pr2<=req_wdata;
                        13:pr3<=req_wdata;
                        14:pr4<=req_wdata;
                        default:begin end
                    endcase
                end else if(!SHADOW_READ) begin
                    case(index)
                        9:ext_data<={1'b0,pr0a};
                        10:ext_data<={1'b0,pr0b};
                        11:ext_data<=pr1;
                        12:ext_data<=pr2;
                        13:ext_data<=pr3;
                        14:ext_data<=pr4;
                        default:ext_data<=0;
                    endcase
                end
            end
        end
    end
endmodule
