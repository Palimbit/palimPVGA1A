// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Independent AC10[6] consumer, PVGA1A 19-73, IBM VGA 2-92/96/97.
// Bounded 256-colour: identity low-nibble palette, all planes, zero panning.
// With GRAPHICS_PANNING or TEXT_PANNING every AC13 value is accepted: one that
// the data sheet does not list (19-75/76) never stops the display.
// Nonidentity palette/masking in 256-colour remain unsupported, not silicon claims.
// Caller renders pixels; consumers opt in to blink, ninth dot and panning.
// Reset values, reserved reads and invalid-access errors are project policies.
// AC10[1] Mono/Color Emulation (19-73/74: 1 = MDA attributes) is a register
// bit of every chip. The character/attribute pair has the same format in both
// settings (IBM VGA 2-16) and the underline scan comes from the CRTC Underline
// Location register (IBM VGA 2-72) in either, so text with AC10[1]=1 goes
// through the same palette, underline and blink path.
// TEXT_MDA is accepted and has no effect.
// SHADOW_READ=1: a read of a data register at 3C1h answers 00; the value is
// supplied by a copy that the host keeps outside this module.
module palim_pvga1a_attribute_regs #(parameter TEXT_MDA=0,TEXT_BLINK=0,TEXT_NINE_DOT=0,TEXT_PANNING=0,TEXT_SPLIT_PANNING=0,OVERSCAN=0,GRAPHICS_PANNING=0,SHADOW_READ=0) (
    input wire clk,reset_n,req_valid,req_write,pixel_ce,
    input wire [15:0] req_addr,
    input wire [7:0] req_wdata,
    input wire color_io,display_active,vertical_retrace,
    input wire palette_locked,ega_compatibility,
    input wire full_rate,input wire [7:0] packed_pixel,
    input wire [3:0] pixel,input wire overscan_pixel,pixel_valid,pixel_half,
    output wire req_ready,
    output reg rsp_valid=0,rsp_error=0,
    output reg [7:0] rsp_rdata=0,
    output wire [7:0] dac_index,
    output wire video_enabled,graphics_supported,text_supported,
    output wire blink_enabled,line_graphics_enabled,panning_compatibility,
    output wire [3:0] horizontal_panning,
    output reg [7:0] overscan=0,
    // shadow_state: [4:0] the index, [5] the next write at 3C0h is data.
    output wire [5:0] shadow_state
);
    reg [5:0] palette[0:15];
    reg [4:0] index=0;
    reg data_phase=0,pas=0;
    reg [7:0] mode=0;
    reg [5:0] planes=0;
    reg [3:0] panning=0,color_select=0;
    // Explicit high/low half from the serializer, not an implicit free-running
    // phase. A blank gap cancels incomplete pairs. Completed bytes are held
    // across the next high half; the caller delays raster one extra clock.
    reg [3:0] high_half=0;reg [7:0] held_index=0;reg have_high=0;
    wire [3:0] nibble=palette[pixel][3:0];
    wire [7:0] paired={high_half,nibble};
    wire identity_palette;
    genvar pi;wire [15:0] identity_entries;
    generate for(pi=0;pi<16;pi=pi+1)begin:identity
        localparam [3:0] ENTRY=pi;
        assign identity_entries[pi]=palette[pi][3:0]==ENTRY;
    end endgenerate
    assign identity_palette=&identity_entries;
    always @(posedge clk)begin
        if(!reset_n)begin high_half<=0;held_index<=0;have_high<=0;end
        else if(pixel_ce)begin
        if(!pixel_valid || !mode[6])begin have_high<=0;held_index<=0;end
        else if(!pixel_half)begin high_half<=nibble;have_high<=1;end
        else if(have_high)begin held_index<=paired;have_high<=0;end
        end
    end
    wire [5:0] mapped=palette[pixel & planes[3:0]];
    // PVGA1A 19-74: all eight overscan bits directly select VID7..VID0.
    assign dac_index=(OVERSCAN && overscan_pixel)?overscan:
        full_rate && mode[6]?packed_pixel:
        mode[6]?(pixel_valid && pixel_half && have_high?paired:held_index):
        {color_select[3:2],mode[7]?color_select[1:0]:mapped[5:4],mapped[3:0]};
    assign video_enabled=pas;
    assign graphics_supported=(!full_rate || mode[6]) && mode[0] && !mode[3] &&
        (!mode[6] || (identity_palette && planes[3:0]==15)) &&
        (GRAPHICS_PANNING!=0 || panning==0);
    assign blink_enabled=mode[3];
    assign line_graphics_enabled=mode[2];
    assign panning_compatibility=mode[5];
    assign horizontal_panning=panning;
    // Consumers must opt in only when they render the blink attribute.
    assign text_supported=!mode[0] && (TEXT_NINE_DOT || !mode[2]) && (TEXT_BLINK || !mode[3]) && !mode[6] && (TEXT_PANNING?(TEXT_SPLIT_PANNING || !mode[5]):(panning==0 || (TEXT_NINE_DOT && panning==8)));
    assign req_ready=reset_n;
    assign shadow_state={data_phase,index};
    reg [1:0] diagnostic;
    always @* case(planes[5:4])
        0:diagnostic={dac_index[2],dac_index[0]};
        1:diagnostic={dac_index[5],dac_index[4]};
        2:diagnostic={dac_index[3],dac_index[1]};
        3:diagnostic={dac_index[7],dac_index[6]};
    endcase
    integer i;
    always @(posedge clk) begin
        if(!reset_n) begin
            index<=0;data_phase<=0;pas<=0;mode<=0;planes<=0;
            overscan<=0;panning<=0;color_select<=0;
            rsp_valid<=0;rsp_error<=0;rsp_rdata<=0;
            for(i=0;i<16;i=i+1) palette[i]<=0;
        end else begin
            rsp_valid<=req_valid;rsp_error<=0;rsp_rdata<=0;
            if(req_valid) begin
                if(req_addr==(color_io?16'h03da:16'h03ba) && !req_write) begin
                    data_phase<=0;
                    rsp_rdata<={2'b0,diagnostic,vertical_retrace,2'b0,!display_active};
                end else if((req_addr==16'h03c0 || ega_compatibility && req_addr==16'h03c1) && req_write) begin
                    data_phase<=!data_phase;
                    if(!data_phase) begin index<=req_wdata[4:0];pas<=req_wdata[5];end
                    else if(index<16) begin
                        // CPU palette access requires PAS=0. Reject misuse explicitly.
                        if(palette_locked)begin end
                        else if(!pas) palette[index[3:0]]<=req_wdata[5:0];
                        else begin rsp_error<=1;rsp_rdata<=8'hff;end
                    end else case(index)
                        16:mode<=req_wdata & 8'hef;
                        17:if(!palette_locked)overscan<=req_wdata;
                        18:planes<=req_wdata[5:0];
                        19:panning<=req_wdata[3:0];
                        20:color_select<=req_wdata[3:0];
                        default:begin rsp_error<=1;rsp_rdata<=8'hff;end
                    endcase
                end else if(req_addr==16'h03c1 && !req_write && !ega_compatibility) begin
                    if(index<16) begin
                        if(!pas) rsp_rdata<=SHADOW_READ?8'h00:{2'b0,palette[index[3:0]]};
                        else begin rsp_error<=1;rsp_rdata<=8'hff;end
                    end else case(index)
                        16:rsp_rdata<=SHADOW_READ?8'h00:mode;
                        17:rsp_rdata<=SHADOW_READ?8'h00:overscan;
                        18:rsp_rdata<=SHADOW_READ?8'h00:{2'b0,planes};
                        19:rsp_rdata<=SHADOW_READ?8'h00:{4'b0,panning};
                        20:rsp_rdata<=SHADOW_READ?8'h00:{4'b0,color_select};
                        default:begin rsp_error<=1;rsp_rdata<=8'hff;end
                    endcase
                end else begin
                    // Index readback is deferred: the p.19-72 heading and note disagree.
                    rsp_error<=1;rsp_rdata<=8'hff;
                end
            end
        end
    end
endmodule
