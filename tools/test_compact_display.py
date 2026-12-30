# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Lockstep of COMPACT_DISPLAY=1 against the same sources with COMPACT_DISPLAY=0.

Both designs receive the stimulus of the authored regression
(tests/palim_pvga1a_video_tb.sv); every output is compared on every clock, as
tools/test_options.py does. Each named set of options is applied to both.

  python tools/test_compact_display.py --verilator ... --make ... --verilator-root ...
      --output build/<new directory> [--sets default board] [--top profile256 monitor]
      [--mutant FILE@@OLD@@NEW ...]

--mutant replaces OLD by NEW once in a copy of FILE used for the compact design
only; the run then has to stop on a lockstep mismatch.
Simulation only; no fit, timing or physical-board claim.
"""
import argparse,hashlib,json,os,re,subprocess,time
from pathlib import Path
from check_profile import PYTHON3,ROOT,verify
import test_options as T

SETS=dict(default={},
          board=dict(SHARED_RASTER=1,SPLIT_ROW_CACHE=1,WINDOW_RAM_DELAY=1,EXTERNAL_DOT_ENABLE=1,STATUS_FROM_REGISTERS=1,
                     ROW_CACHE_RAM_STYLE='"M9K, no_rw_check"'),
          all=dict(T.OPTIONS_JOB))

def main():
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--verilator',required=True,type=Path);p.add_argument('--make',required=True,type=Path)
    p.add_argument('--verilator-root',required=True,type=Path);p.add_argument('--output',required=True,type=Path)
    p.add_argument('--sets',nargs='+',choices=list(SETS),default=['default','board'])
    p.add_argument('--top',nargs='+',choices=['profile256','monitor'],default=['profile256'])
    p.add_argument('--host',action='store_true',help='COMPACT_HOST=1 as well on the side under test (long reset)')
    p.add_argument('--mutant',action='append',default=[],metavar='FILE@@OLD@@NEW')
    a=p.parse_args();m=verify();out=a.output.resolve()
    assert out.is_relative_to((ROOT/'build').resolve()) and not out.exists();out.mkdir(parents=True)
    sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
    env=dict(os.environ);env['VERILATOR_ROOT']=a.verilator_root.resolve().as_posix()
    env['PATH']=str(a.make.resolve().parent)+os.pathsep+env['PATH']
    if os.name=='nt':env['PATH']='C:/msys64/usr/bin;'+env['PATH']
    sources=[ROOT/e['path'] for e in m['sources']]
    memory=ROOT/'tests/palim_pvga1a_video_memory.sv'
    results={};jobs=[]
    def run(folder,name,command):
        start=time.time()
        with (folder/name).open('wb') as log:
            r=subprocess.run(list(map(str,command)),cwd=folder,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=3000)
        jobs.append(dict(log=str((folder/name).relative_to(out)),exit_code=r.returncode,seconds=round(time.time()-start,3)))
        return r.returncode,(folder/name).read_text(errors='replace')
    def lockstep(name,top,parameters,mutant=None):
        folder=out/name;folder.mkdir()
        dut=list(sources)
        if top=='monitor':
            # No monitor load: Input Status 0 then follows the 16 threshold the regression expects.
            parameters=dict(parameters,MONITOR_LOAD=0)
            dut=[ROOT/'rtl/monitor/palim_pvga1a_video.v' if f.name=='palim_pvga1a_video.v' else f for f in dut]+[ROOT/'rtl/monitor/palim_pvga1a_monitor_sense.v']
        reference,modules=T.prefixed({f.name:f.read_bytes() for f in dut})
        ref=[]
        for file_name,text in reference.items():(folder/file_name).write_bytes(text.encode());ref.append(folder/file_name)
        if mutant:
            file_name,old,new=mutant.split('@@')
            i=[k for k,f in enumerate(dut) if f.name==file_name];assert len(i)==1,file_name
            text=dut[i[0]].read_bytes().decode();assert text.count(old)==1,f'{mutant}: {text.count(old)} matches'
            (folder/file_name).write_bytes(text.replace(old,new).encode());dut[i[0]]=folder/file_name
        fixture=T.fixture(dict(parameters,COMPACT_DISPLAY=1,**(dict(COMPACT_HOST=1) if a.host else {})),True,'palim_pvga1a_video',dict(parameters),OUTPUTS=T.CURRENT_OUTPUTS,long_reset=a.host)
        (folder/'lockstep_tb.sv').write_bytes(fixture.encode())
        for step,command in (('verilate.log',[a.verilator,'--cc','-fno-inline-cfuncs','--exe','--main','--timing','--assert','-Wno-fatal','-GNATIVE_MEMORY=1',
                '-Werror-PINMISSING','-Werror-UNDRIVEN','-Werror-MULTIDRIVEN','-Werror-LATCH','-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0',
                '--top-module','palim_pvga1a_video_tb','--Mdir','obj',*dut,*ref,folder/'lockstep_tb.sv',memory]),
                ('build.log',[a.make,'-C','obj','-f','Vpalim_pvga1a_video_tb.mk','-j4',PYTHON3])):
            code,log=run(folder,step,command)
            if code:raise RuntimeError(f'{name} {step}\n'+log[-4500:])
        code,log=run(folder,'simulation.log',[folder/'obj'/('Vpalim_pvga1a_video_tb'+('.exe' if os.name=='nt' else ''))])
        for f in (folder/'obj').iterdir():
            if f.is_file():f.unlink()
        if mutant:
            found=re.search(r'lockstep mismatch at cycle (\d+)',log)
            results[name]=dict(mutant=mutant,rejected=bool(code),by='lockstep mismatch at cycle '+found.group(1) if found else (log.strip().splitlines() or ['no output'])[-1][:200])
            print('REJECTED' if code else 'SURVIVED',name,mutant,flush=True)
            return
        if code:raise RuntimeError(f'{name}\n'+log[-3000:])
        cycles=re.search(r'PASS lockstep cycles=(\d+)',log);assert cycles,log[-2000:]
        text=13 if all(f'PASS text frame profile{k} ' in log for k in range(13)) else 0
        graphics=len(re.findall(r'PASS graphics frame mode\d samples=',log))
        assert text==13 and graphics==12,log[-2000:]
        results[name]=dict(top=top,parameters={k:str(v) for k,v in parameters.items()},compared_clock_cycles=int(cycles.group(1)),
                           compared_output_bits=sum(w for _,w in T.CURRENT_OUTPUTS),mismatches=0,text_profiles=text,graphics_frames=graphics)
        print('PASS',name,results[name]['compared_clock_cycles'],'cycles',flush=True)
    if a.mutant:
        for k,mutant in enumerate(a.mutant):lockstep(f'mutant{k}',a.top[0],SETS[a.sets[0]],mutant)
        assert all(r['rejected'] for r in results.values()),'a mutant survived'
    else:
        for top in a.top:
            for name in a.sets:lockstep(f'{top}-{name}',top,SETS[name])
    result=dict(result='pass',scope='Simulation: COMPACT_DISPLAY=1 against 0, every output on every clock; no fit, timing or physical-board claim',
        provenance_sha256=sha(ROOT/'provenance.json'),results=results,jobs=jobs)
    (out/'result.json').write_bytes((json.dumps(result,indent=2)+'\n').encode());print('PASS compact display:',', '.join(results))
if __name__=='__main__':main()
