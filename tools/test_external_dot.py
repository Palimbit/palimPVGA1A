# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Qualify EXTERNAL_DOT_ENABLE (2026-11-28).

The authored regression tests/palim_pvga1a_video_tb.sv is run on copies that
change only the video clock the bench supplies and, where needed, the build:

  tick       EXTERNAL_DOT_ENABLE=1, dot_ce from the bench's internal-rate tick
             (the rates the default build makes for itself).
  every      EXTERNAL_DOT_ENABLE=1, dot_ce on every fabric edge (VCLK = MCLK).
  gaps       EXTERNAL_DOT_ENABLE=1, dot_ce on two of every three edges.
  random     EXTERNAL_DOT_ENABLE=1, dot_ce on a pseudo-random 7 of 8 edges.
  ignored    the default build with a pseudo-random dot_ce, in lockstep with a
             second default build whose dot_ce is 0: every output on every
             clock must match (the input is ignored).

Every run must pass the whole regression: the same text and graphics frames,
pixel by pixel, whatever the dot rate. The copy also checks on every clock
that vclk_select is Miscellaneous Output bits 3:2 and pclk_divided is Clocking
Mode bit 3. The cursor check of the regression assumes one dot per clock in
the 28 MHz text mode. In the copies with a slower dot rate it is checked
when the counter moves, and the first-line probe, which samples one pixel per
clock, is skipped; the frame checks still compare every pixel.
Simulation only; no fit, timing or physical-board claim."""
import argparse,hashlib,json,os,re,subprocess,time
from pathlib import Path
from check_profile import PYTHON3,ROOT,verify

DUT='palim_pvga1a_video dut(.*);'
SOURCE=" palim_pvga1a_video_tick dot_source(.clk(clk),.reset_n(reset_n),.clock_select(vclk_select),.divided(1'b0),.pixel_ce(dot_ce));"
CURSOR='if(cursor_cycles>0 && ('
PROBE_INK="if(x<4 && {red,green,blue}!=16'hffff)"
PROBE_EMPTY="if(x>=12 && x<720 && {red,green,blue}!=0)"
OUTPUTS=['req_ready','rsp_valid','rsp_error','rsp_unclaimed','rsp_data','backend_valid','backend_write','backend_addr','backend_wdata',
         'backend_mask','video_valid','video_reserved','video_addr','raster_x','raster_y','raster_visible','configured','fault','hsync',
         'vsync','pixel_ce_out','raster_border','red','blue','green','vclk_select','pclk_divided','crt_irq','ds16_n','sfdbk_n','scan_config']
INPUTS=['clk','reset_n','bridge_idle','req_valid','req_io','req_write','req_addr','req_data','backend_ready','backend_rsp',
        'backend_error','backend_rdata','video_ready','video_rsp','video_data']
PATTERN=" reg [15:0] dot_lfsr=16'hace1;always @(posedge clk)dot_lfsr<={dot_lfsr[14:0],dot_lfsr[15]^dot_lfsr[13]^dot_lfsr[12]^dot_lfsr[10]};\n"

def bench(job):
    s=(ROOT/'tests/palim_pvga1a_video_tb.sv').read_text().replace('\r\n','\n')
    assert s.count(DUT)==1 and s.count(SOURCE)==1 and s.count(CURSOR)==1
    check=(' always @(negedge clk)if(reset_n && (vclk_select!==dut.misc[3:2] || pclk_divided!==dut.seq_clocking[3]))\n'
           '  $fatal(1,"vclk_select/pclk_divided do not follow Miscellaneous Output 3:2 / Clocking Mode 3");\n')
    if job=='tick':return s.replace(DUT,'palim_pvga1a_video #(.EXTERNAL_DOT_ENABLE(1)) dut(.*);\n'+check)
    if job!='ignored':
        rule={'every':"1'b1",'gaps':'dot_count!=2','random':'dot_lfsr[2:0]!=0'}[job]
        source=(" reg [1:0] dot_count=0;always @(posedge clk)dot_count<=dot_count==2?2'd0:dot_count+2'd1;\n"+PATTERN+
                f" assign dot_ce={rule};")
        s=s.replace(SOURCE,source).replace(CURSOR,'if(cursor_cycles>0 && dut.text_engine.timing.x!=previous_x && (')
        if job!='every':
            assert s.count(PROBE_INK)==1 and s.count(PROBE_EMPTY)==1
            s=s.replace(PROBE_INK,'if(0 && '+PROBE_INK[3:]).replace(PROBE_EMPTY,'if(0 && '+PROBE_EMPTY[3:])
        return s.replace(DUT,'palim_pvga1a_video #(.EXTERNAL_DOT_ENABLE(1)) dut(.*);\n'+check)
    s=s.replace(SOURCE,PATTERN+" assign dot_ce=dot_lfsr[2:0]!=0;")
    ports=','.join([f'.{n}({n})' for n in INPUTS]+[".dot_ce(1'b0)",".monitor_detect(1'b0)"]+[f'.{n}(quiet_{n})' for n in OUTPUTS])
    wires=''.join(f' wire [$bits({n})-1:0] quiet_{n};\n' for n in OUTPUTS)
    compare=(' wire [$bits({'+','.join(OUTPUTS)+'})-1:0] lock_dut={'+','.join(OUTPUTS)+'};\n'
             ' wire [$bits({'+','.join(OUTPUTS)+'})-1:0] lock_quiet={'+','.join('quiet_'+n for n in OUTPUTS)+'};\n'
             ' longint lock_cycles=0;\n always @(posedge clk)begin lock_cycles++;\n'
             '  if(lock_dut!==lock_quiet)$fatal(1,"dot_ce changed the default build at cycle %0d",lock_cycles);end\n'
             ' final $display("PASS lockstep cycles=%0d",lock_cycles);\n')
    return s.replace(DUT,DUT+'\n'+check+wires+f' palim_pvga1a_video quiet({ports});\n'+compare)

def main():
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--verilator',required=True,type=Path);p.add_argument('--make',required=True,type=Path)
    p.add_argument('--verilator-root',required=True,type=Path);p.add_argument('--output',required=True,type=Path)
    a=p.parse_args();m=verify();out=a.output.resolve()
    assert out.is_relative_to((ROOT/'build').resolve()) and not out.exists();out.mkdir(parents=True)
    sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
    env=dict(os.environ);env['VERILATOR_ROOT']=a.verilator_root.resolve().as_posix()
    env['PATH']=str(a.make.resolve().parent)+os.pathsep+env['PATH']
    if os.name=='nt':env['PATH']='C:/msys64/usr/bin;'+env['PATH']
    sources=[ROOT/e['path'] for e in m['sources']];memory=ROOT/'tests/palim_pvga1a_video_memory.sv'
    jobs=[];results={}
    def run(folder,name,command):
        start=time.time()
        with (folder/name).open('wb') as log:
            r=subprocess.run(list(map(str,command)),cwd=folder,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=6000)
        jobs.append(dict(log=str((folder/name).relative_to(out)),exit_code=r.returncode,seconds=round(time.time()-start,3),sha256=sha(folder/name)))
        if r.returncode:raise RuntimeError((folder/name).read_text(errors='replace')[-4500:])
    for job in ['tick','every','gaps','random','ignored']:
        folder=out/job;folder.mkdir();(folder/'external_dot_tb.sv').write_text(bench(job))
        run(folder,'verilate.log',[a.verilator,'--cc','-fno-inline-cfuncs','--exe','--main','--timing','--assert','-Wno-fatal',
            '-Werror-PINMISSING','-Werror-UNDRIVEN','-Werror-MULTIDRIVEN','-Werror-LATCH',
            '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0','--top-module','palim_pvga1a_video_tb','--Mdir','obj',
            *sources,folder/'external_dot_tb.sv',memory])
        run(folder,'build.log',[a.make,'-C','obj','-f','Vpalim_pvga1a_video_tb.mk','-j4',PYTHON3])
        run(folder,'simulation.log',[folder/'obj'/('Vpalim_pvga1a_video_tb'+('.exe' if os.name=='nt' else ''))])
        for f in (folder/'obj').iterdir():
            if f.is_file() and f.suffix in ('.gch','.o','.a','.d'):f.unlink()
        log=(folder/'simulation.log').read_text(errors='replace')
        assert 'PASS MiSTer shared text/graphics' in log,log[-3000:]
        frames=len(re.findall(r'^PASS (?:text|graphics) frame',log,re.M));assert frames==25,frames
        results[job]=dict(frames=frames)
        if job=='ignored':
            cycles=re.search(r'PASS lockstep cycles=(\d+)',log);assert cycles;results[job]['lockstep_cycles']=int(cycles.group(1))
        print('PASS',job,flush=True)
    result=dict(result='pass',scope='Simulation of the 256 KiB profile; no fit, timing or physical-board claim',
        provenance_sha256=sha(ROOT/'provenance.json'),bench_sha256=sha(ROOT/'tests/palim_pvga1a_video_tb.sv'),runner_sha256=sha(Path(__file__)),
        results=results,jobs=jobs)
    (out/'result.json').write_bytes((json.dumps(result,indent=2)+'\n').encode())
    print('PASS external dot enable: regression with dot_ce from the internal rates, every edge, 2 of 3 and 7 of 8; default build ignores dot_ce')
if __name__=='__main__':main()
