// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
// Authored host-to-pixel vectors. Arithmetic below is a separate oracle from
// the RTL bit permutations. No hierarchical writes initialize the RAM.
if(MEMORY_BYTES>262144)begin
 for(integer fmt=1;fmt<=2;fmt++)begin
  for(integer testno=0;testno<(MEMORY_BYTES/262144)*2+1;testno++)begin
   automatic integer words=MEMORY_BYTES/4;
   automatic integer span=MEMORY_BYTES==524288?65536:262144;
   automatic bit through_formatted_host=testno==(MEMORY_BYTES/262144)*2;
   automatic integer start=through_formatted_host ?
    (fmt==1?81923:40963) :
    (testno/2)*65536+(testno%2?65533:123);
   automatic integer count=fmt==1?8100:16032;
   pair(20'h3ce,11,0);pair(20'h3ce,9,0);pair(20'h3ce,10,0);
   graphics_clip=0;page_bytes=0;fine_pixels=0;split_line=-1;program_graphics(fmt==1?1:0);
   pair(20'h3ce,11,MEMORY_BYTES==524288?8'h80:8'hc0);
   pair(20'h3d4,20,fmt==1?0:8'h40);pair(20'h3d4,23,8'ha3);
   pattern_salt=fmt*19+testno*37+91;
   pair(20'h3c4,4,through_formatted_host?(fmt==1?2:14):6);
   pair(20'h3ce,6,through_formatted_host && fmt==1?7:5);
   pair(20'h3ce,5,through_formatted_host && fmt==1?16:0);
   for(integer plane=0;plane<4;plane++)begin
    pair(20'h3c4,2,8'(1<<plane));
    for(integer n=0;n<count;n++)begin
     automatic integer ca=(start+n)%words;
     automatic integer ma=(MEMORY_BYTES==524288?(ca/65536)*65536:0)+
      ((ca*(1<<fmt))%span)+(ca%span)/(span/(1<<fmt));
     automatic integer address=through_formatted_host?
      ((start+n)*(1<<fmt)+(fmt==1?plane%2:plane)):ma;
     automatic integer offset=address;
     if(through_formatted_host)begin
      if(offset<0 || offset/4096>=64)$fatal(1,"fixture used excluded PR0 bank");
      pair(20'h3ce,9,8'(offset/4096));
     end else pair(20'h3ce,9,8'((address/4096)&((words/4096)-1)));
     bus(0,1,20'ha0000+20'(offset&4095),fmt==1?pattern_byte(n,plane):pattern_byte(n*4+plane,0),0,0);
    end
   end
   pair(20'h3ce,5,fmt==1?0:64);
   pair(20'h3ce,13,8'((start/65536)<<3));
   pair(20'h3d4,12,8'(start>>8));pair(20'h3d4,13,8'(start));
   check_frame(fmt==1?1:0);
   $display("PASS extended frame capacity=%0d format=%0d start=%h formatted_host=%0d",MEMORY_BYTES,fmt,start,through_formatted_host);$fflush();
  end
 end
 // Extended word text: cells straddle the end of installed memory. Glyphs
 // still use the ordinary byte-planar font path, independently of cell mode.
 pair(20'h3ce,11,0);pair(20'h3ce,9,0);pair(20'h3ce,10,0);program_text(1);
 pair(20'h3ce,11,MEMORY_BYTES==524288?8'h80:8'hc0);
 pair(20'h3c4,4,6);pair(20'h3ce,5,0);pair(20'h3ce,6,5);
 for(integer plane=0;plane<2;plane++)begin
  pair(20'h3c4,2,8'(1<<plane));
  for(integer n=0;n<2000;n++)begin
   automatic integer ca=(MEMORY_BYTES/4-1024+n)%(MEMORY_BYTES/4);
   automatic integer span=MEMORY_BYTES==524288?65536:262144;
   automatic integer ma=(MEMORY_BYTES==524288?(ca/65536)*65536:0)+((ca*2)%span)+(ca%span)/(span/2);
   pair(20'h3ce,9,8'((ma/4096)&((MEMORY_BYTES/16384)-1)));
   bus(0,1,20'ha0000+20'(ma&4095),plane==0?8'h41:8'(15-(n%40)%2),0,0);
  end
 end
 pair(20'h3ce,13,8'(((MEMORY_BYTES/4-1024)/65536)<<3));
 pair(20'h3d4,12,8'hfc);pair(20'h3d4,13,0);
 check_text_frame(1);
 $display("PASS extended word text capacity=%0d crossing=allocation_end",MEMORY_BYTES);$fflush();
end
