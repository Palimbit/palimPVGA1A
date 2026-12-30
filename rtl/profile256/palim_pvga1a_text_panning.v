// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
`timescale 1ns/1ps
// PVGA1A 19-75/76: 9-dot register 8 means zero, 0..7 mean 1..8.
// 8-dot register 0..7 selects the same number of pixels. The other values are
// not in the table and lower config_supported: they shift like 8 with nine dots
// and like their bits 2-0 with eight. No byte panning, 256-color interpretation
// or AC10[5] line-compare compatibility here.
module palim_pvga1a_text_panning (
    input wire pixel_ce,
    input wire nine_dot,input wire [3:0] horizontal_panning,
    output wire [3:0] shift,output wire config_supported
);
    assign config_supported=nine_dot?horizontal_panning<=8:horizontal_panning<8;
    assign shift=nine_dot?(horizontal_panning[3]?4'd0:horizontal_panning+4'd1):{1'b0,horizontal_panning[2:0]};
endmodule

// Source position for a complete row of COLUMNS cells, including a spare cell
// at the right. Snapshot panning at line_start. Begin with the panned glyph
// point, then consume the next cell at each wrap. Caller clips to display width.
module palim_pvga1a_text_pan_position #(parameter COLUMNS=81,NINE_DOT=1) (
    input wire pixel_ce,
    input wire clk,reset_n,active_line,line_start,input wire [11:0] x,
    input wire [3:0] shift,input wire config_supported,
    output wire source_visible,cell_start,output wire [3:0] dot_index
);
    localparam WIDTH=NINE_DOT?9:8;
    reg [3:0] saved_shift=0,dot=0;reg saved_supported=0;
    wire [3:0] effective_shift=line_start?shift:saved_shift;
    wire supported=line_start?(config_supported && shift<WIDTH):saved_supported;
    assign dot_index=line_start?shift:dot;
    assign source_visible=reset_n && active_line && supported && x<COLUMNS*WIDTH-effective_shift;
    assign cell_start=source_visible && (line_start || dot==0);
    always @(posedge clk) if(!reset_n || pixel_ce) begin
        if(!reset_n) begin saved_shift<=0;dot<=0;saved_supported<=0;end
        else if(line_start) begin
            saved_shift<=shift;saved_supported<=config_supported && shift<WIDTH;
            dot<=shift==WIDTH-1?0:shift+1'b1;
        end else dot<=dot==WIDTH-1?0:dot+1'b1;
    end
endmodule

// Match the FIFO raster pipeline; no extra pixel phase is introduced.
// RAM_DELAY=0 keeps the flip-flop pipeline. RAM_DELAY=1 stores delays of 16 or
// more enables in a circular memory with ramstyle RAM_STYLE: the same
// LEAD_CYCLES latency, enable holds and zero start-up/reset mask. One spare
// cell prevents mixed-port read/write collisions.
module palim_pvga1a_video_window #(parameter LEAD_CYCLES=128,parameter RAM_DELAY=0,parameter RAM_STYLE="M9K") (
    input wire pixel_ce,
    input wire clk,reset_n,visible,input wire horizontal_blank,vertical_blank,
    output wire visible_out
);
 generate if(!RAM_DELAY || LEAD_CYCLES<16)begin:register_delay
    reg pipe[0:LEAD_CYCLES-1];reg q=0;integer i;
    initial for(i=0;i<LEAD_CYCLES;i=i+1) pipe[i]=0;
    assign visible_out=q;
    always @(posedge clk) if(!reset_n || pixel_ce) begin
        if(!reset_n) begin
            for(i=0;i<LEAD_CYCLES;i=i+1) pipe[i]<=0;q<=0;
        end else begin
            pipe[0]<=visible && !horizontal_blank && !vertical_blank;
            for(i=1;i<LEAD_CYCLES;i=i+1) pipe[i]<=pipe[i-1];
            q<=pipe[LEAD_CYCLES-1];
        end
    end
 end else begin:ram_delay
  localparam AW=$clog2(LEAD_CYCLES+1);
  (* ramstyle=RAM_STYLE *) reg memory[0:LEAD_CYCLES];
  reg payload;reg [AW-1:0] pointer=0;reg qualified=0;
  assign visible_out=qualified?payload:1'b0;
  wire [AW-1:0] next_pointer=pointer==LEAD_CYCLES?0:pointer+1'b1;
  // No reset on payload. Read one slot ahead; a word returns after N enables.
  // No reliance on read-during-write behavior of the physical memory block.
  always @(posedge clk)if(reset_n && pixel_ce)begin
`ifndef SYNTHESIS
   assert(next_pointer!=pointer) else $fatal(1,"video delay RAM address collision");
`endif
   payload<=memory[next_pointer];memory[pointer]<=visible && !horizontal_blank && !vertical_blank;
  end
  always @(posedge clk)if(!reset_n || pixel_ce)begin
   if(!reset_n)begin pointer<=0;qualified<=0;end
   else begin
    pointer<=next_pointer;
    // First wrap reads the first initialized sample; no separate fill counter.
    qualified<=qualified || pointer==LEAD_CYCLES;
   end
  end
 end endgenerate
endmodule
