// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Included by the generated parameterized copy of the immutable video fixture.
// Only accepted host writes initialize VRAM. Check real rendered pixels.
 if(MEMORY_BYTES>262144)begin
  for(integer bank=1;bank<MEMORY_BYTES/262144;bank++)begin
   for(integer crossing=0;crossing<2;crossing++)begin
    graphics_clip=0;program_graphics(1);
    pair(20'h3ce,11,MEMORY_BYTES==524288?8'h80:8'hc0);
    pattern_salt=bank*29+crossing*67+49;
    for(integer plane=0;plane<4;plane++)begin
     pair(20'h3c4,2,8'(1<<plane));
     for(integer n=0;n<8000;n++)begin
      automatic integer address=(bank*65536+(crossing?65280:0)+n)%(MEMORY_BYTES/4);
      if(n==0 || (address&4095)==0)
       pair(20'h3ce,9,8'((address/4096)&((MEMORY_BYTES/16384)-1)));
      bus(0,1,20'ha0000+20'(address&4095),pattern_byte(n,plane),0,0);
     end
    end
    pair(20'h3ce,13,8'(bank<<3));
    pair(20'h3d4,12,crossing?8'hff:0);pair(20'h3d4,13,0);
    check_frame(1);
    $display("PASS high frame capacity=%0d bank=%0d crossing=%0d",MEMORY_BYTES,bank,crossing);$fflush();
   end
  end
 end
