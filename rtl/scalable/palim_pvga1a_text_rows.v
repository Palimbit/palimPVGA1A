// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Capacity-parameterized derivative; see profiles.json and docs/memory-profiles.md.
`timescale 1ns/1ps
// FPGA two-bank cache: 80 columns, up to 32 glyph scans; caller supplies CRTC counter base.
// Reuse cell quads by formatted MA tag; 20/21 byte or 40/41 word quads plus 80*ceil(height/4) font quads.
// MA follows the datasheet formatter. Byte/word low-row subset only.
// Two banks contain complete row snapshots, not historical PVGA1A fetch timing.
// Caller owns banks: never fill the bank being rendered. Shared reset also
// cancels backend responses. Font block selectors are latched at fill start.
// SPLIT_ROW_CACHE=1 stores glyph quads (2048x32) and per-cell metadata
// (256x20) in two power-of-two memories instead of one 1296x52 memory.
// ROW_CACHE_RAM_STYLE is the ramstyle of whichever form is built.
module palim_pvga1a_text_rows #(parameter integer MEMORY_BYTES=262144, parameter integer ADDR_BITS=$clog2(MEMORY_BYTES/4),parameter SPLIT_ROW_CACHE=0,parameter ROW_CACHE_RAM_STYLE="M10K") (
    input wire pixel_ce,
    input wire clk,reset_n,fill_valid,fill_bank,
    input wire [17:0] fill_counter_base,input wire [6:0] columns,
    input wire [4:0] fill_maximum,
    input wire [7:0] fill_pr2,
    input wire [7:0] fill_mode,
    input wire [1:0] fill_pr1,
    input wire [2:0] font_a_block,font_b_block,
    output wire fill_ready,
    output reg done=0,done_bank=0,fault=0,
    output wire video_valid,video_reserved,
    output wire [ADDR_BITS-1:0] video_addr,
    input wire video_ready,video_rsp_valid,
    input wire [127:0] video_rsp_rdata,
    input wire render_bank,
    input wire [6:0] render_column,
    input wire [4:0] render_scan,
    output reg [51:0] render_data,
    // The request reads a glyph: only planes 2 and 3 of the quad are used.
    output wire video_font
);
    localparam IDLE=0,CELL_REQ=1,CELL_WAIT=2,PICK=3,FONT_REQ=4,FONT_WAIT=5,CELL_CHECK=6;
    reg [2:0] state=IDLE;
    reg bank=0;reg [17:0] base=0;
    reg [6:0] column=0;reg [2:0] chunk=0,last_chunk=0;reg [7:0] saved_pr2=0;reg plane3=0;reg [7:0] character=0;
    reg [2:0] saved_a=0,saved_b=0;
    reg [1:0] saved_pr1=0;
    reg [7:0] saved_mode=0;reg [ADDR_BITS-1:0] cell_tag=0;reg cell_tag_valid=0;
    wire [ADDR_BITS-1:0] cell_ma;wire format_supported;
    wire [17:0] logical_ma;
    palim_pvga1a_memory_address_vce #(.MEMORY_BYTES(MEMORY_BYTES)) format (.pixel_ce(pixel_ce),
        .modified_addr(20'd0),.host_address_supported(1'b0),.cpu_address_mode(2'd0),
        .pr1_high(saved_pr1),.gc_memory_map(2'd0),.misc_output_bit5(1'b0),
        .counter_address(base+{11'b0,column}),.row_scan(5'd0),
        .underline_location(7'd0),.mode_control(saved_mode),
        .cpu_supported(),.cpu_ma(),.crtc_supported(format_supported),.crtc_ma(logical_ma),
        .cpu_bank64(),.crtc_bank64(),.plane_address_bits(),.plane_bytes());
    assign cell_ma=logical_ma[ADDR_BITS-1:0];
    reg [127:0] cells=0;reg [15:0] glyph_base=0;
    reg [7:0] attribute=0;reg [3:0] foreground=0;
    wire [31:0] cell_word=cells[cell_ma[1:0]*32+:32];
    wire accepted=video_valid && video_ready;
    wire waiting=state==CELL_WAIT || state==FONT_WAIT;
    assign fill_ready=reset_n && !fault && state==IDLE;
    assign video_valid=reset_n && !fault && (state==CELL_REQ || state==FONT_REQ);
    assign video_reserved=reset_n && !fault && state!=IDLE;
    assign video_font=state==FONT_REQ || state==FONT_WAIT;
    assign video_addr=(state==CELL_REQ || state==CELL_WAIT)?{cell_ma[ADDR_BITS-1:2],2'b0}:ADDR_BITS'(glyph_base)+ADDR_BITS'({chunk,2'b0});
    wire write_entry=reset_n && !fault && video_rsp_valid && (state==FONT_WAIT || state==FONT_REQ && accepted);
    wire [10:0] write_address=(bank?11'd648:11'd0)+{1'b0,column,3'b0}+{8'b0,chunk};
    wire [10:0] read_address=(render_bank?11'd648:11'd0)+{1'b0,render_column,3'b0}+{8'b0,render_scan[4:2]};
    wire [31:0] glyph_quad=plane3?
        {video_rsp_rdata[127:120],video_rsp_rdata[95:88],video_rsp_rdata[63:56],video_rsp_rdata[31:24]}:
        {video_rsp_rdata[119:112],video_rsp_rdata[87:80],video_rsp_rdata[55:48],video_rsp_rdata[23:16]};
    wire [51:0] write_data={character,foreground,attribute,glyph_quad};
    // No reset on RAM payload: banks are published only after every requested entry is
    // written. OLD_DATA is acceptable because render/fill banks must differ.
    generate if(SPLIT_ROW_CACHE)begin:split_cache
        // Glyph quads vary by scan group; the cell metadata is identical
        // across groups in the same fill. Publish a bank only when all its
        // glyph quads and metadata are complete.
        (* ramstyle=ROW_CACHE_RAM_STYLE *) reg [31:0] glyphs[0:2047];
        (* ramstyle=ROW_CACHE_RAM_STYLE *) reg [19:0] cell_metadata[0:255];
        always @(posedge clk) if(!reset_n || pixel_ce) begin
            if(write_entry)begin
                glyphs[{bank,column,chunk}]<=glyph_quad;
                cell_metadata[{bank,column}]<={character,foreground,attribute};
            end
            render_data<={cell_metadata[{render_bank,render_column}],glyphs[{render_bank,render_column,render_scan[4:2]}]};
        end
    end else begin:joined_cache
        (* ramstyle=ROW_CACHE_RAM_STYLE, ram_style="block" *) reg [51:0] cache[0:1295];
        always @(posedge clk) if(!reset_n || pixel_ce) begin
            if(write_entry)cache[write_address]<=write_data;
            render_data<=cache[read_address];
        end
    end endgenerate
    always @(posedge clk) if(!reset_n || pixel_ce) begin
        if(!reset_n)begin
            state<=IDLE;saved_pr1<=0;saved_pr2<=0;last_chunk<=0;plane3<=0;character<=0;bank<=0;base<=0;saved_a<=0;saved_b<=0;saved_mode<=0;cell_tag<=0;cell_tag_valid<=0;column<=0;chunk<=0;
            cells<=0;glyph_base<=0;attribute<=0;foreground<=0;done<=0;done_bank<=0;fault<=0;
        end else begin
            done<=0;
            if(video_rsp_valid && !waiting && !accepted)fault<=1;
            if(fill_valid && fill_ready)begin
                if(fill_pr2[7:6]!=0 || (fill_mode[3:0] & 4'b1011)!=4'h3 || !fill_mode[7] ||
                    (fill_pr1==2 && MEMORY_BYTES<524288) || (fill_pr1==3 && MEMORY_BYTES<1048576) ||
                    (fill_pr1!=0 && !fill_mode[6] && !fill_mode[5]))fault<=1;
                else begin
                    state<=CELL_CHECK;bank<=fill_bank;saved_pr2<=fill_pr2;last_chunk<=fill_maximum[4:2];base<=fill_counter_base;saved_mode<=fill_mode;cell_tag_valid<=0;
                    saved_a<=font_a_block;saved_b<=font_b_block;saved_pr1<=fill_pr1;column<=0;chunk<=0;
                end
            end
            case(state)
                CELL_CHECK:state<=cell_tag_valid && cell_tag=={cell_ma[ADDR_BITS-1:2],2'b0}?PICK:CELL_REQ;
                CELL_REQ:if(accepted)state<=CELL_WAIT;
                FONT_REQ:if(accepted)state<=FONT_WAIT;
                PICK:begin
                    glyph_base<={cell_word[11]?saved_a:saved_b,cell_word[7:0],5'b0};
                    character<=cell_word[7:0];plane3<=saved_pr2[5] && (!saved_pr2[2] || cell_word[12]);
                    attribute<=cell_word[15:8];foreground<={(saved_a==saved_b && cell_word[11]),cell_word[10:8]};
                    chunk<=0;state<=FONT_REQ;
                end
                default:begin end
            endcase
            if(video_rsp_valid && (waiting || accepted))begin
                if(state==CELL_REQ || state==CELL_WAIT)begin cells<=video_rsp_rdata;cell_tag<={cell_ma[ADDR_BITS-1:2],2'b0};cell_tag_valid<=1;state<=PICK;end
                else if(chunk!=last_chunk)begin chunk<=chunk+1'b1;state<=FONT_REQ;end
                else if(column==columns-1)begin done<=1;done_bank<=bank;state<=IDLE;end
                else begin column<=column+1'b1;state<=CELL_CHECK;end
            end
        end
    end
endmodule
