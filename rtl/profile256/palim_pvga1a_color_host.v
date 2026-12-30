// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Storage-free colour/planar host router over the register and CPU datapath
// modules; connect backend to a planar storage adapter. No video RAM here.
// COMPACT_HOST=1: the data registers of the CRT controller, sequencer,
// graphics, extension, attribute and Miscellaneous Output are read back from
// a copy kept in spare words of the palette memory. A write is merged into
// the copy in the clock after it is taken. The copy is cleared in the 128
// clocks that follow the start of a reset, and no request is taken until that
// is done. config_change marks the clock in which a register bit that sets
// the display format takes a new value.
module palim_pvga1a_color_host #(parameter COMPACT_HOST=0,parameter TEXT_MDA=0,TEXT_BLINK=0,TEXT_NINE_DOT=0,TEXT_PANNING=0,TEXT_SPLIT_PANNING=0,OVERSCAN=0,GRAPHICS_PANNING=0,parameter [3:0] RESET_PR5_STATUS=0,parameter PR0_SEVEN_BIT_OFFSET=0,parameter LOCKED_PR_READABLE=0,parameter PR1_ADDRESSING_ONLY=0) (
    input wire clk,reset_n,req_valid,req_io,req_write,pixel_ce,
    input wire [19:0] req_addr,
    input wire [7:0] req_wdata,
    output wire req_ready,rsp_valid,rsp_error,
    output wire [7:0] rsp_rdata,
    output wire rsp_unclaimed,
    output wire backend_valid,backend_write,input wire backend_ready,
    output wire [15:0] backend_addr,output wire [31:0] backend_wdata,
    output wire [3:0] backend_mask,input wire backend_rsp,backend_error,
    input wire [31:0] backend_rdata,output wire [31:0] latches,
    output wire [199:0] crtc_config,
    output wire [7:0] miscellaneous_output,
    input wire display_active,vertical_retrace,
    input wire [3:0] pixel,input wire [7:0] packed_pixel,input wire overscan_pixel,pixel_valid,pixel_half,
    output wire [17:0] pixel_rgb,
    output wire video_enabled,graphics_supported,text_supported,
    output wire blink_enabled,line_graphics_enabled,panning_compatibility,
    output wire [3:0] horizontal_panning,
    output wire [15:0] font_a_offset,font_b_offset,
    output wire [5:0] clocking_mode,
    output wire [3:0] memory_mode,
    output wire [7:0] pr1,pr2,pr3,pr4,
    output wire [6:0] pr0a,pr0b,
    output wire [3:0] gc_miscellaneous,
    output wire [6:0] graphics_mode,
    output wire config_change
);
    wire accept=req_valid && req_ready;
    reg busy=0,local_rsp=0,local_error=0;reg [7:0] local_data=0;
    // Error/FF represents an unclaimed legacy read in this acknowledged bus.
    // Accepted backend work drains; disabling memory blocks only new requests.
    // PR4[4] tristates the DRAM control and address pins "for testing purposes"
    // (PVGA1A 19-11, 19-94). The chip still decodes the CPU cycle, so a claimed
    // request keeps answering with an error and does not reach the backend; a
    // request the chip does not claim is reported by the planar host instead.
    wire ega_read=pr4[1] && req_io && !req_write &&
        (req_addr==20'h3c1 || req_addr==20'h3c8 || req_addr==20'h3c9 ||
         req_addr==20'h3b8 || req_addr==20'h3b9 || req_addr==20'h3d8 || req_addr==20'h3d9);
    wire status0=pr4[1] && req_io && !req_write && req_addr==20'h3c2;
    wire planar_memory_claimed;
    wire blocked_memory=pr4[4] && planar_memory_claimed;
    wire local_select=ega_read || status0 || blocked_memory;
    always @(posedge clk)begin
        if(!reset_n)begin local_rsp<=0;local_error<=0;local_data<=0;end
        else begin
            local_rsp<=accept && local_select;local_error<=0;local_data<=0;
            if(accept && local_select)begin local_error<=!status0;local_data<=status0?8'h10:8'hff;end
        end
    end
    wire ac_select=req_io && (req_addr==20'h003c0 || req_addr==20'h003c1 ||
        req_addr==(miscellaneous_output[0]?20'h003da:20'h003ba));
    wire dac_select=req_io && req_addr>=20'h003c6 && req_addr<=20'h003c9;
    wire ac_ready,dac_ready,core_ready,ac_rsp,dac_rsp,core_rsp,ac_error,dac_error,core_error;
    wire [7:0] ac_data,dac_data,core_data,dac_index;

    wire ac_text_supported,ac_graphics_supported;
    // Full-rate PR4[0] has a separate byte consumer, not this nibble-pair path.
    // Full-rate and normal graphics consumers are connected outside this module.
    assign graphics_supported=ac_graphics_supported && !pr2[7:6];
    // Extended memory, no chain4 or clock division/blanking. Default: 8 dots
    // with AC13=0. Nine-dot default uses AC13=8; panning consumers opt in.
    assign text_supported=!pr2[7:6] && !pr4[0] && ac_text_supported && memory_mode[1] && !memory_mode[3] && ((clocking_mode & 6'b010111)==6'b000001 ? (TEXT_PANNING!=0 || horizontal_panning==0):
        TEXT_NINE_DOT && (clocking_mode & 6'b010111)==0 && (TEXT_PANNING!=0 || horizontal_panning==8));
    wire shadow_blocked,shadow_answer;wire [7:0] shadow_q;
    assign req_ready=reset_n && !busy && !shadow_blocked && (local_select?1'b1:ac_select?ac_ready:dac_select?dac_ready:core_ready);
    assign rsp_valid=local_rsp || ac_rsp || dac_rsp || core_rsp;
    assign rsp_error=(local_rsp && local_error) || (ac_rsp && ac_error) || (dac_rsp && dac_error) || (core_rsp && core_error);
    assign rsp_rdata=shadow_answer && !rsp_error?shadow_q:local_rsp?local_data:ac_rsp?ac_data:dac_rsp?dac_data:core_data;
    wire [5:0] ac_state;wire [20:0] core_state;
    wire shadow_use,shadow_write;wire [7:0] shadow_address,shadow_wdata;
    generate if(COMPACT_HOST)begin:shadow
        // Words 00-18h CRT controller, 20-34h attribute, 40-4Eh graphics and
        // extension, 50-54h sequencer, 58h Miscellaneous Output.
        wire [4:0] crtc_index=core_state[4:0];wire [7:0] crtc_allowed=core_state[12:5];
        wire [2:0] seq_index=core_state[15:13];wire [3:0] gc_index=core_state[19:16];wire unlocked=core_state[20];
        wire [4:0] ac_index=ac_state[4:0];wire ac_data_phase=ac_state[5];
        wire io=accept && !local_select && req_io;
        wire crtc_port=req_addr==(miscellaneous_output[0]?20'h003d5:20'h003b5);
        wire ac_write_port=req_addr==20'h003c0 || pr4[1] && req_addr==20'h003c1;
        reg [6:0] word;reg [7:0] writable;reg stored,readable;
        always @* begin
            word=7'h58;writable=8'h00;stored=0;readable=0;
            if(crtc_port)begin word={2'b00,crtc_index};writable=crtc_allowed;stored=crtc_index<=24;readable=1;end
            else case(req_addr)
                20'h003c0,20'h003c1:begin
                    word={2'b01,ac_index};stored=ac_write_port && ac_data_phase;readable=req_addr[0];
                    if(!ac_index[4])begin writable=8'h3f;if(pr4[2] || video_enabled)stored=0;end
                    else case(ac_index[2:0])
                        0:writable=8'hef;
                        1:begin writable=8'hff;if(pr4[2])stored=0;end
                        2:writable=8'h3f;
                        3,4:writable=8'h0f;
                        default:stored=0;
                    endcase
                    if(ac_index[4:3]==2'b11)stored=0;
                end
                20'h003c5:begin
                    word={4'b1010,seq_index};stored=seq_index<=4;readable=1;
                    case(seq_index)0:writable=8'h03;1:writable=8'h3d;2:writable=8'h0f;3:writable=8'h3f;default:writable=8'h0e;endcase
                end
                20'h003cf:begin
                    word={3'b100,gc_index};stored=gc_index<=8 || gc_index!=15 && unlocked;readable=gc_index!=15;
                    case(gc_index)
                        0,1,2,6,7:writable=8'h0f;
                        3:writable=8'h1f;
                        4:writable=8'h03;
                        5:writable=8'h7b;
                        9,10:writable=8'h7f;
                        default:writable=8'hff;
                    endcase
                end
                20'h003c2:begin writable={~pr3[7:6],6'b101111};stored=1;end
                20'h003cc:readable=1;
                default:begin end
            endcase
        end
        reg [6:0] clearing=0;reg cleared=0,reset_seen=1,pending=0,answer=0;
        reg [6:0] pending_word=0;reg [7:0] pending_data=0,pending_mask=0;
        wire [7:0] merged=(shadow_q & ~pending_mask) | (pending_data & pending_mask);
        reg [7:0] format_bits;
        always @* casez(pending_word)
            7'h08:format_bits=8'h9f;
            7'h0a,7'h0b,7'h0c,7'h0d,7'h0e,7'h0f,7'h19,7'h1a,7'h1b,7'h1c,7'h1d,7'h1e,7'h1f:format_bits=8'h00;
            7'b00?????:format_bits=8'hff;
            7'h45:format_bits=8'h70;
            7'h4c:format_bits=8'hff;
            7'h4d:format_bits=8'he7;
            7'h4e:format_bits=8'h03;
            7'h51:format_bits=8'h1f;
            7'h53:format_bits=8'hff;
            7'h58:format_bits=8'hff;
            default:format_bits=8'h00;
        endcase
        assign config_change=pending && ((shadow_q^merged) & format_bits)!=0;
        assign shadow_blocked=!cleared;assign shadow_answer=answer;
        assign shadow_use=!(accept && !local_select && dac_select);
        assign shadow_write=!cleared || pending;
        assign shadow_address={1'b0,!cleared?clearing:pending?pending_word:word};
        assign shadow_wdata=cleared?merged:8'h00;
        always @(posedge clk)begin
            reset_seen<=reset_n;
            if(!reset_n && reset_seen)begin clearing<=0;cleared<=0;end
            else if(!cleared)begin clearing<=clearing+7'd1;if(clearing==7'h7f)cleared<=1;end
            if(!reset_n)begin pending<=0;answer<=0;end
            else begin
                pending<=io && req_write && stored;answer<=io && !req_write && readable;
                if(io)begin pending_word<=word;pending_data<=req_wdata;pending_mask<=writable;end
            end
        end
    end else begin:direct
        assign shadow_blocked=0;assign shadow_answer=0;assign config_change=0;
        assign shadow_use=0;assign shadow_write=0;assign shadow_address=0;assign shadow_wdata=0;
    end endgenerate
    always @(posedge clk) begin
        if(!reset_n) busy<=0;
        else begin if(rsp_valid) busy<=0;if(accept) busy<=1;end
    end
    palim_pvga1a_attribute_regs #(.SHADOW_READ(COMPACT_HOST),.TEXT_MDA(TEXT_MDA),.TEXT_BLINK(TEXT_BLINK),.TEXT_NINE_DOT(TEXT_NINE_DOT),.TEXT_PANNING(TEXT_PANNING),.TEXT_SPLIT_PANNING(TEXT_SPLIT_PANNING),.OVERSCAN(OVERSCAN),.GRAPHICS_PANNING(GRAPHICS_PANNING)) attributes(.clk(clk),.reset_n(reset_n),
        .req_valid(accept && !local_select && ac_select),.req_write(req_write),.req_addr(req_addr[15:0]),
        .req_wdata(req_wdata),.req_ready(ac_ready),.rsp_valid(ac_rsp),.rsp_error(ac_error),.rsp_rdata(ac_data),
        .pixel_ce(pixel_ce),.full_rate(pr4[0]),.packed_pixel(packed_pixel),.palette_locked(pr4[2]),.ega_compatibility(pr4[1]),.color_io(miscellaneous_output[0]),.display_active(display_active),.vertical_retrace(vertical_retrace),
        .pixel(pixel),.overscan_pixel(overscan_pixel),.pixel_valid(pixel_valid),.pixel_half(pixel_half),.dac_index(dac_index),.video_enabled(video_enabled),.graphics_supported(ac_graphics_supported),
        .text_supported(ac_text_supported),.blink_enabled(blink_enabled),.line_graphics_enabled(line_graphics_enabled),.panning_compatibility(panning_compatibility),.horizontal_panning(horizontal_panning),.overscan(),.shadow_state(ac_state));
    palim_pvga1a_ramdac #(.SHADOW(COMPACT_HOST)) dac(.clk(clk),.reset_n(reset_n),.req_valid(accept && !local_select && dac_select),.req_write(req_write),
        .req_addr(req_addr[15:0]),.req_wdata(req_wdata),.req_ready(dac_ready),
        .rsp_valid(dac_rsp),.rsp_error(dac_error),.rsp_rdata(dac_data),.pixel_index(dac_index),.pixel_rgb(pixel_rgb),
        .shadow_use(shadow_use),.shadow_write(shadow_write),.shadow_address(shadow_address),.shadow_wdata(shadow_wdata),.shadow_q(shadow_q));
    palim_pvga1a_extension_host #(.SHADOW_READ(COMPACT_HOST),.RESET_PR5_STATUS(RESET_PR5_STATUS),.PR0_SEVEN_BIT_OFFSET(PR0_SEVEN_BIT_OFFSET),.LOCKED_PR_READABLE(LOCKED_PR_READABLE),.PR1_ADDRESSING_ONLY(PR1_ADDRESSING_ONLY)) planar(.clk(clk),.reset_n(reset_n),.req_valid(accept && !local_select && !ac_select && !dac_select),
        .req_io(req_io),.req_write(req_write),.req_addr(req_addr),.req_wdata(req_wdata),
        .req_ready(core_ready),.rsp_valid(core_rsp),.rsp_error(core_error),.rsp_rdata(core_data),.req_memory_claimed(planar_memory_claimed),.rsp_unclaimed(rsp_unclaimed),
        .backend_valid(backend_valid),.backend_write(backend_write),.backend_ready(backend_ready),
        .backend_addr(backend_addr),.backend_wdata(backend_wdata),.backend_mask(backend_mask),
        .backend_rsp(backend_rsp),.backend_error(backend_error),.backend_rdata(backend_rdata),.latches(latches),.crtc_config(crtc_config),.miscellaneous_output(miscellaneous_output),
        .font_a_offset(font_a_offset),.font_b_offset(font_b_offset),.clocking_mode(clocking_mode),.memory_mode(memory_mode),.graphics_mode(graphics_mode),.gc_miscellaneous(gc_miscellaneous),.pr1(pr1),.pr2(pr2),.pr3(pr3),.pr4(pr4),.pr0a(pr0a),.pr0b(pr0b),.shadow_state(core_state));
endmodule
