// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Block-RAM storage for a FIFO head that behaves as an asynchronous read. The owner keeps
// occupancy/pointers and masks output while empty. Shared reset cancels work.
// Prefetch next head on pop; explicitly forward read/write collisions so no
// vendor mixed-port read-during-write behaviour is required. No added CE edge.
module palim_pvga1a_fifo_head_bram #(
    parameter WIDTH=128, DEPTH=8, AW=$clog2(DEPTH),
    parameter RAM_STYLE="M10K, no_rw_check"
)(
    input wire clk,reset_n,advance,push,pop,
    input wire [AW-1:0] head,tail,
    input wire [WIDTH-1:0] data_in,
    output wire [WIDTH-1:0] data_out
);
    (* ramstyle=RAM_STYLE *) reg [WIDTH-1:0] words[0:DEPTH-1];
    reg [WIDTH-1:0] prefetched,forwarded;
    reg forward_valid=0;
    wire [AW-1:0] next_head=head==DEPTH-1?0:head+1'b1;
    wire [AW-1:0] read_head=pop?next_head:head;
    always @(posedge clk) if(reset_n && advance)begin
        prefetched<=words[read_head];
        if(push)words[tail]<=data_in;
    end
    always @(posedge clk)begin
        if(!reset_n)forward_valid<=0;
        else if(advance)begin
            forward_valid<=push && tail==read_head;
            if(push && tail==read_head)forwarded<=data_in;
        end
    end
    assign data_out=forward_valid?forwarded:prefetched;
endmodule
