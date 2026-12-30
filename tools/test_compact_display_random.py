# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Random side-by-side run of the display path with COMPACT_DISPLAY=0 and 1.

tests/compact_display_random_tb.sv drives the shared raster, both engines and
the fetch transport of each setting with the same random stimulus and compares
every output on every clock.

  python tools/test_compact_display_random.py --verilator ... --make ... --verilator-root ...
      --output build/<new directory> [--rounds N] [--seeds 1 2 ...] [--mutant FILE@@OLD@@NEW ...]

--mutant replaces OLD by NEW once in a copy of FILE, a source or the bench; the
run then has to stop on a difference. Simulation only; no fit, timing or physical-board claim.
"""
import argparse,json,os,re,subprocess,time
from pathlib import Path
from check_profile import PYTHON3,ROOT,verify
def main():
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--verilator',required=True,type=Path);p.add_argument('--make',required=True,type=Path)
    p.add_argument('--verilator-root',required=True,type=Path);p.add_argument('--output',required=True,type=Path)
    p.add_argument('--rounds',type=int,default=400);p.add_argument('--seeds',type=int,nargs='+',default=[1,2,3])
    p.add_argument('--mutant',action='append',default=[],metavar='FILE@@OLD@@NEW')
    a=p.parse_args();m=verify();out=a.output.resolve()
    assert out.is_relative_to((ROOT/'build').resolve()) and not out.exists();out.mkdir(parents=True)
    env=dict(os.environ);env['VERILATOR_ROOT']=a.verilator_root.resolve().as_posix()
    env['PATH']=str(a.make.resolve().parent)+os.pathsep+env['PATH']
    if os.name=='nt':env['PATH']='C:/msys64/usr/bin;'+env['PATH']
    sources=[ROOT/e['path'] for e in m['sources'] if not e['path'].endswith('palim_pvga1a_video.v')]
    def run(folder,name,command):
        with (folder/name).open('wb') as log:
            r=subprocess.run(list(map(str,command)),cwd=folder,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=3000)
        return r.returncode,(folder/name).read_text(errors='replace')
    def build(name,mutant=None):
        folder=out/name;folder.mkdir();files=list(sources)+[ROOT/'tests/compact_display_random_tb.sv']
        if mutant:
            file_name,old,new=mutant.split('@@')
            i=[k for k,f in enumerate(files) if f.name==file_name];assert len(i)==1,file_name
            text=files[i[0]].read_bytes().decode();assert text.count(old)==1,f'{mutant}: {text.count(old)} matches'
            (folder/file_name).write_bytes(text.replace(old,new).encode());files[i[0]]=folder/file_name
        for step,command in (('verilate.log',[a.verilator,'--cc','-fno-inline-cfuncs','--exe','--main','--timing','--assert','-Wno-fatal',f'-GROUNDS={a.rounds}',
                '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0','--top-module','compact_display_random_tb','--Mdir','obj',
                *files]),
                ('build.log',[a.make,'-C','obj','-f','Vcompact_display_random_tb.mk','-j4',PYTHON3])):
            code,log=run(folder,step,command)
            if code:raise RuntimeError(f'{name} {step}\n'+log[-4500:])
        return folder
    def simulate(folder,seed):
        start=time.time()
        code,log=run(folder,f'seed{seed}.log',[folder/'obj'/('Vcompact_display_random_tb'+('.exe' if os.name=='nt' else '')),f'+seed={seed}'])
        return code,log,round(time.time()-start,1)
    results={}
    if a.mutant:
        for k,mutant in enumerate(a.mutant):
            folder=build(f'mutant{k}',mutant);rejected=None
            for seed in a.seeds:
                code,log,_=simulate(folder,seed)
                if code:rejected=seed;break
            for f in (folder/'obj').iterdir():
                if f.is_file():f.unlink()
            found=re.search(r'MISMATCH cycle (\d+)',log)
            results[f'mutant{k}']=dict(mutant=mutant,rejected=rejected is not None,seed=rejected,by='difference at cycle '+found.group(1) if found else log.strip().splitlines()[-1][:200])
            print('REJECTED' if rejected is not None else 'SURVIVED',k,mutant,flush=True)
        assert all(r['rejected'] for r in results.values()),'a mutant survived'
    else:
        folder=build('run')
        for seed in a.seeds:
            code,log,seconds=simulate(folder,seed)
            if code:raise RuntimeError(f'seed {seed}\n'+log[-3000:])
            line=re.search(r'PASS compact display random rounds=(\d+) ran=(\d+) faulted=(\d+) starved=(\d+) cycles=(\d+) visible=(\d+)',log);assert line,log[-2000:]
            results[f'seed{seed}']=dict(zip(('rounds','ran','faulted','starved','cycles','visible_dots'),map(int,line.groups())),seconds=seconds)
            print('PASS seed',seed,results[f'seed{seed}'],flush=True)
        for f in (folder/'obj').iterdir():
            if f.is_file():f.unlink()
    (out/'result.json').write_bytes((json.dumps(dict(result='pass',scope='Simulation: display path with COMPACT_DISPLAY=1 beside 0 under random stimulus, every output on every clock; no fit, timing or physical-board claim',results=results),indent=2)+'\n').encode())
    print('PASS compact display random:',', '.join(results))
if __name__=='__main__':main()
