# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Qualify opt-in capacities using the real backend, host and raster pipeline.

--param NAME=VALUE (repeatable) sets build options of palim_pvga1a_video in the
video and text suites; without it the defaults are tested, as before."""
import argparse,hashlib,json,os,re,subprocess,time
from pathlib import Path
from check_profile import PYTHON3,ROOT,verify

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--verilator',required=True,type=Path);p.add_argument('--make',required=True,type=Path)
 p.add_argument('--verilator-root',required=True,type=Path);p.add_argument('--output',required=True,type=Path)
 p.add_argument('--capacities',nargs='+',type=int,default=[256,512,1024]);p.add_argument('--suites',nargs='+',choices=['memory','video','transport','text'],default=['memory','video','transport'])
 p.add_argument('--param',action='append',default=[],metavar='NAME=VALUE')
 a=p.parse_args();verify();m=json.loads((ROOT/'profiles.json').read_text())
 options=dict(item.split('=',1) for item in a.param);option_ports=''.join(f',.{k}({v})' for k,v in options.items())
 assert all(str(k) in m['profiles'] for k in a.capacities)
 out=a.output.resolve();assert out.is_relative_to((ROOT/'build').resolve()) and not out.exists();out.mkdir(parents=True)
 sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
 sources=[ROOT/n for n in m['sources']];assert len(sources)==len(set(p.name for p in sources))==49
 # Each derivative is kept consistent with the recorded state of its profile256 base.
 for d in m['derivatives']:assert sha(ROOT/d['derived_from'])==d['base_sha256'] and sha(ROOT/d['path'])==d['sha256'],d['path']
 evidence_files=sources+[ROOT/'profiles.json',Path(__file__),ROOT/'tests/memory_capacity_tb.sv',ROOT/'tests/transport_capacity_tb.sv',ROOT/'tests/capacity_frames.svh',ROOT/'tests/extended_frames.svh',ROOT/'tests/palim_pvga1a_video_tb.sv',ROOT/'tests/palim_pvga1a_video_memory.sv']
 input_hashes={str(f.relative_to(ROOT)):sha(f) for f in evidence_files}
 env=dict(os.environ);env['VERILATOR_ROOT']=a.verilator_root.resolve().as_posix();env['PATH']=str(a.make.resolve().parent)+os.pathsep+env['PATH']
 if os.name=='nt':env['PATH']='C:/msys64/usr/bin;'+env['PATH']
 receipts=[]
 def run(folder,name,cmd):
  start=time.time()
  with (folder/name).open('wb') as f:r=subprocess.run(list(map(str,cmd)),cwd=folder,env=env,stdout=f,stderr=subprocess.STDOUT,timeout=1200)
  receipt=dict(log=str((folder/name).relative_to(out)),seconds=round(time.time()-start,3),exit_code=r.returncode,sha256=sha(folder/name));receipts.append(receipt)
  if r.returncode:raise RuntimeError((folder/name).read_text(errors='replace')[-6000:])
  print('PASS',folder.name,name,flush=True)
 for kib in a.capacities:
  for suite in a.suites:
   folder=out/f'{suite}-{kib}';folder.mkdir();top={'memory':'memory_capacity_tb','transport':'transport_capacity_tb','video':'palim_pvga1a_video_tb','text':'palim_pvga1a_video_tb'}[suite]
   fixtures=[ROOT/f'tests/{top}.sv']
   if suite in ('video','text'):
    # Parameterize a COPY, never mutate the historical fixture or its hashes.
    s=(ROOT/'tests/palim_pvga1a_video_tb.sv').read_text()
    s=s.replace('parameter NATIVE_MEMORY=0','parameter NATIVE_MEMORY=1,parameter MEMORY_BYTES=262144,parameter AW=$clog2(MEMORY_BYTES/4)')
    s=s.replace('[15:0]backend_addr,video_addr','[AW-1:0]backend_addr,video_addr').replace('[15:0]saved_addr','[AW-1:0]saved_addr')
    s=s.replace('palim_pvga1a_video dut','palim_pvga1a_video #(.MEMORY_BYTES(MEMORY_BYTES)'+option_ports+') dut')
    # With one shared raster the observed counters live in the top.
    if options.get('SHARED_RASTER','0')!='0':s=s.replace('dut.text_engine.timing.','dut.shared.raster.timing.').replace('dut.graphics_engine.timing.','dut.shared.raster.timing.')
    s=s.replace('palim_pvga1a_video_memory storage','palim_pvga1a_video_memory #(.MEMORY_BYTES(MEMORY_BYTES)) storage')
    s=s.replace('ram[0:65535]','ram[0:MEMORY_BYTES/4-1]')
    s=s.replace('function [7:0] pattern_byte','integer pattern_salt=0;\n function [7:0] pattern_byte').replace("^(plane*83)^8'h5a", "^(plane*83)^pattern_salt^8'h5a")
    anchor='  reset_n=0;repeat(3)@(negedge clk);if(configured'
    assert s.count(anchor)==1
    s=s.replace(anchor,(ROOT/'tests/capacity_frames.svh').read_text()+'\n'+(ROOT/'tests/extended_frames.svh').read_text()+'\n'+anchor)
    if suite=='text':
     assert kib>256
     text_case=(ROOT/'tests/extended_frames.svh').read_text().split(' // Extended word text:',1)[1].split('\n',1)[1].rsplit('end',1)[0]
     s=s.split(' initial begin\n  for(integer n=0;n<65536;n++)ram[n]=0;',1)[0]
     s+=' initial begin repeat(3)@(negedge clk);reset_n=1;\n'+text_case+'\n$finish;end\nendmodule\n'
    (folder/'video_tb.sv').write_bytes(s.encode())
    s=(ROOT/'tests/palim_pvga1a_video_memory.sv').read_text()
    s=s.replace('module palim_pvga1a_video_memory(', 'module palim_pvga1a_video_memory #(parameter MEMORY_BYTES=262144,parameter AW=$clog2(MEMORY_BYTES/4)) (')
    s=s.replace('[15:0] backend_addr','[AW-1:0] backend_addr').replace('[15:0] video_addr','[AW-1:0] video_addr')
    s=s.replace('palim_pvga1a_vram_bram vram','palim_pvga1a_vram_bram #(.MEMORY_BYTES(MEMORY_BYTES)) vram')
    (folder/'memory.sv').write_bytes(s.encode());fixtures=[folder/'video_tb.sv',folder/'memory.sv']
   run(folder,'verilate.log',[a.verilator,'--cc','-fno-inline-cfuncs','--exe','--main','--timing','--assert','-Wno-fatal',
    '-Werror-PINMISSING','-Werror-UNDRIVEN','-Werror-MULTIDRIVEN','-Werror-LATCH',
    f'-GMEMORY_BYTES={kib*1024}','-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0','--top-module',top,'--Mdir','obj',*sources,*fixtures])
   run(folder,'build.log',[a.make,'-C','obj','-f',f'V{top}.mk','-j4','VERILATOR_ROOT='+env['VERILATOR_ROOT'],PYTHON3])
   binary=folder/'obj'/('V'+top+('.exe' if os.name=='nt' else ''))
   run(folder,'simulation.log',[binary])
   log=(folder/'simulation.log').read_text()
   if suite=='memory':assert f'PASS capacity={kib*1024} bytes:' in log
   elif suite=='transport':assert f'PASS transport capacity={kib*1024}' in log
   elif suite=='text':assert f'PASS extended word text capacity={kib*1024}' in log
   else:
    assert 'PASS MiSTer shared text/graphics' in log and 'PASS VRAM error propagation' in log
    extended=4*(kib//256)+2 if kib>256 else 0
    assert len(re.findall(r'PASS text frame profile',log))==13+(kib>256)
    assert len(re.findall(r'PASS high frame capacity=',log))==2*(kib//256-1)
    assert len(re.findall(r'PASS extended frame capacity=',log))==extended
    assert len(re.findall(r'PASS extended word text capacity=',log))==int(kib>256)
    assert len(re.findall(r'PASS graphics frame mode',log))==12+2*(kib//256-1)+extended
   # Bound disk usage: remove only regenerable objects under this new build.
   for f in (folder/'obj').iterdir():
    if f.is_file() and f.suffix in ('.gch','.o','.a','.d'):f.unlink()
 assert all(sha(ROOT/n)==h for n,h in input_hashes.items()),'Input changed during regression'
 result=dict(result='pass',scope='Simulation of opt-in capacity profiles; no board fit or physical-board claim',capacities_KiB=a.capacities,suites=a.suites,options=options,input_hashes=input_hashes,
  sources={str(f.relative_to(ROOT)):sha(f) for f in sources},fixtures={str(f.relative_to(ROOT)):sha(f) for f in [ROOT/'tests/memory_capacity_tb.sv',ROOT/'tests/capacity_frames.svh',ROOT/'tests/palim_pvga1a_video_tb.sv',ROOT/'tests/palim_pvga1a_video_memory.sv']},runner_sha256=sha(Path(__file__)),profiles_sha256=sha(ROOT/'profiles.json'),jobs=receipts)
 (out/'result.json').write_bytes((json.dumps(result,indent=2)+'\n').encode());print('PASS capacity regression',flush=True)
if __name__=='__main__':main()
