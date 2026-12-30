// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Logical MA wiring from PVGA1A 19-87/88; CRT controls 19-62/63.
// CPU format is an explicit caller-supplied class, NOT inferred from CRT mode.
// No plane selection, packed SDRAM index or physical CAS waveform is generated.
module palim_pvga1a_memory_address_vce #(
    parameter integer MEMORY_BYTES=262144 // 256 KiB; larger sizes opt in
)(
    input wire pixel_ce,
    input wire [19:0] modified_addr,
    input wire host_address_supported,
    input wire [1:0] cpu_address_mode, // 0=byte,1=word,2=dword;3 rejected
    input wire [1:0] pr1_high, gc_memory_map,
    input wire misc_output_bit5,
    input wire [17:0] counter_address,
    input wire [4:0] row_scan,
    input wire [6:0] underline_location,
    input wire [7:0] mode_control,
    output wire cpu_supported, crtc_supported,
    output wire [17:0] cpu_ma, crtc_ma,
    output wire cpu_bank64, crtc_bank64,
    output wire [4:0] plane_address_bits,
    output wire [18:0] plane_bytes
);
    wire [1:0] crt_mode=underline_location[6] ? 2'd2 : (mode_control[6] ? 2'd0 : 2'd1);
    wire [20:0] requested_bytes=pr1_high<2 ? 21'd262144 :
        (pr1_high==2 ? 21'd524288 : 21'd1048576);
    wire capacity_ok=(MEMORY_BYTES==262144 || MEMORY_BYTES==524288 || MEMORY_BYTES==1048576) &&
                     requested_bytes<=MEMORY_BYTES;
    assign cpu_supported=capacity_ok && host_address_supported && cpu_address_mode!=3;
    // The extended word tables print CA15 at MA0, whereas the wrap footnote
    // mentions CA13. Admit their explicit CA15 case; defer the ambiguity.
    assign crtc_supported=capacity_ok && (pr1_high==0 || crt_mode!=1 || mode_control[5]);
    assign plane_address_bits=pr1_high[1] ? (pr1_high[0] ? 5'd18 : 5'd17) : 5'd16;
    assign plane_bytes=pr1_high<2 ? 19'd65536 : (pr1_high==2 ? 19'd131072 : 19'd262144);
    function [17:0] cpu_table;
        input [19:0] a;
        input [1:0] size,mode,map;
        input xr_bit5;
        begin
            cpu_table=0;
            case(size)
                0:case(mode)
                    0:cpu_table={2'b0,a[15:0]};
                    1:cpu_table={2'b0,a[15:1],map!=0 ? !xr_bit5 : a[16]};
                    2:cpu_table={2'b0,a[15:2],a[15],a[14]};
                    default:cpu_table=0;
                endcase
                1:case(mode)
                    0:cpu_table={2'b0,a[15:0]};
                    1:cpu_table={2'b0,a[15:1],a[16]};
                    2:cpu_table={2'b0,a[15:2],a[17:16]};
                    default:cpu_table=0;
                endcase
                2:case(mode)
                    0:cpu_table={1'b0,a[16:0]};
                    1:cpu_table={1'b0,a[17],a[15:1],a[16]};
                    2:cpu_table={1'b0,a[18],a[15:2],a[17:16]};
                    default:cpu_table=0;
                endcase
                3:case(mode)
                    0:cpu_table=a[17:0];
                    1:cpu_table={a[17:1],a[18]};
                    2:cpu_table={a[17:2],a[19:18]};
                    default:cpu_table=0;
                endcase
            endcase
        end
    endfunction
    function [17:0] crt_table;
        input [17:0] ca;
        input [1:0] size,mode;
        input [7:0] control;
        input [4:0] scan;
        begin
            crt_table=0;
            case(size)
                0:case(mode)
                    0:crt_table={2'b0,ca[15:0]};
                    1:crt_table={2'b0,ca[14:0],control[5]?ca[15]:ca[13]};
                    2:crt_table={2'b0,ca[13:0],ca[13],ca[12]};
                    default:crt_table=0;
                endcase
                1:case(mode)
                    0:crt_table={2'b0,ca[15:0]};
                    1:crt_table={2'b0,ca[14:0],ca[15]};
                    2:crt_table={2'b0,ca[13:0],ca[15:14]};
                    default:crt_table=0;
                endcase
                2:case(mode)
                    0:crt_table={1'b0,ca[16:0]};
                    1:crt_table={1'b0,ca[16],ca[14:0],ca[15]};
                    2:crt_table={1'b0,ca[16],ca[13:0],ca[15:14]};
                    default:crt_table=0;
                endcase
                3:case(mode)
                    0:crt_table=ca;
                    1:crt_table={ca[16:0],ca[17]};
                    2:crt_table={ca[15:0],ca[17:16]};
                    default:crt_table=0;
                endcase
            endcase
            if(!control[0])crt_table[13]=scan[0];
            if(!control[1])crt_table[14]=scan[1];
        end
    endfunction
    assign cpu_ma=cpu_supported ? cpu_table(modified_addr,pr1_high,cpu_address_mode,gc_memory_map,misc_output_bit5) : 18'b0;
    assign crtc_ma=crtc_supported ? crt_table(counter_address,pr1_high,crt_mode,mode_control,row_scan) : 18'b0;
    // In the 512KiB layout the table's MA16 controls external CAS banking.
    // It remains part of the logical 17-bit address; these outputs are tags.
    assign cpu_bank64=pr1_high==2 && cpu_ma[16];
    assign crtc_bank64=pr1_high==2 && crtc_ma[16];
endmodule
