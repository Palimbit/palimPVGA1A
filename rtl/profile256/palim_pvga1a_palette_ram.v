// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// Two synchronous read ports, CPU write port, no reset of palette contents.
// Pixel read/write collision deliberately forwards the new entry in both models.
// EXTRA_WORDS=1 doubles the memory: the CPU port reaches 256 more words above
// the palette, which start at zero; the pixel port reads the palette only.
module palim_pvga1a_palette_ram #(parameter EXTRA_WORDS=0) (
    input wire clk,cpu_write,
    input wire [7+(EXTRA_WORDS!=0):0] cpu_address,
    input wire [7:0] pixel_address,
    input wire [17:0] cpu_data,
    output wire [17:0] cpu_q,pixel_q
);
    wire [17:0] raw_pixel;
    reg collision=0;
    reg [17:0] forwarded=0;
    always @(posedge clk) begin
        collision<=cpu_write && cpu_address=={1'b0,pixel_address};
        forwarded<=cpu_data;
    end
    assign pixel_q=collision?forwarded:raw_pixel;
`ifdef FPGAMATCH_ALTERA_RAM
    altsyncram #(
        .operation_mode("BIDIR_DUAL_PORT"),.intended_device_family("Cyclone IV E"),
        .width_a(18),.widthad_a(EXTRA_WORDS?9:8),.numwords_a(EXTRA_WORDS?512:256),
        .width_b(18),.widthad_b(EXTRA_WORDS?9:8),.numwords_b(EXTRA_WORDS?512:256),
        .outdata_reg_a("UNREGISTERED"),.outdata_reg_b("UNREGISTERED"),
        .address_reg_b("CLOCK0"),.indata_reg_b("CLOCK0"),.wrcontrol_wraddress_reg_b("CLOCK0"),
        .read_during_write_mode_port_a("OLD_DATA"),
        .read_during_write_mode_mixed_ports("DONT_CARE"),
        .power_up_uninitialized("TRUE"),.ram_block_type("M9K")
    ) ram (.clock0(clk),.address_a(cpu_address),.data_a(cpu_data),.wren_a(cpu_write),
        .q_a(cpu_q),.address_b(EXTRA_WORDS?{1'b0,pixel_address}:pixel_address),.data_b(18'b0),.wren_b(1'b0),.q_b(raw_pixel));
`else
    reg [17:0] entries[0:(EXTRA_WORDS?511:255)];
    reg [17:0] a_q,b_q;
    integer word;
    initial if(EXTRA_WORDS)for(word=256;word<512;word=word+1)entries[word]=0;
    always @(posedge clk) begin
        a_q<=entries[cpu_address];b_q<=entries[pixel_address];
        if(cpu_write) entries[cpu_address]<=cpu_data;
    end
    assign cpu_q=a_q;
    assign raw_pixel=b_q;
`endif
endmodule
