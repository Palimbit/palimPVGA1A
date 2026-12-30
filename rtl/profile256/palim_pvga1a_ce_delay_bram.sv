// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Shift-register-equivalent delay counted only on advance edges. The RAM is
// never reset: warm-up masks its uninitialized contents. Read the next slot
// while writing the current slot, so enabled RAM accesses never collide.
module palim_pvga1a_ce_delay_bram #(
 parameter integer WIDTH=10, DEPTH=128,
 parameter [WIDTH-1:0] RESET_VALUE=0,
 parameter RAM_STYLE="M9K, no_rw_check"
)(input wire clk,reset_n,advance,input wire[WIDTH-1:0]data_in,
 output wire[WIDTH-1:0]data_out);
 // synthesis translate_off
 initial if(WIDTH<1 || DEPTH<1)$fatal(1,"Delay width/depth must be positive");
 // synthesis translate_on
 generate if(DEPTH==1)begin:single
  reg[WIDTH-1:0]value=RESET_VALUE;
  always@(posedge clk)
   if(!reset_n)value<=RESET_VALUE;else if(advance)value<=data_in;
  assign data_out=value;
 end else begin:ring
  localparam integer PW=$clog2(DEPTH);
  reg[PW-1:0]write_pos=0;
  reg live=0;
  wire[PW-1:0]next_pos=write_pos==DEPTH-1?{PW{1'b0}}:write_pos+1'b1;
  (* ramstyle=RAM_STYLE *) reg[WIDTH-1:0]words[0:DEPTH-1];
  reg[WIDTH-1:0]read_value=0;
  always@(posedge clk)if(reset_n && advance)begin
   read_value<=words[next_pos];
   words[write_pos]<=data_in;
  end
  always@(posedge clk)begin
   if(!reset_n)begin write_pos<=0;live<=0;end
   else if(advance)begin
    write_pos<=next_pos;
    // The first wrap of the write position ends warm-up; no second counter.
    live<=live || write_pos==DEPTH-1;
   end
  end
  assign data_out=live?read_value:RESET_VALUE;
  // synthesis translate_off
  always@(posedge clk)if(reset_n && advance && write_pos==next_pos)
   $fatal(1,"Delay RAM read/write collision");
  // synthesis translate_on
 end endgenerate
endmodule
