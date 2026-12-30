# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Check a mode change with the screen off, where the graphics engine starts
on a format that no mode uses.

tests/blanked_mode_change_tb.sv goes from nine-dot text to that state and back
eight times, for 0.5 to 60 ms. It is run on the current sources with

  STATUS_FROM_REGISTERS=1  the text comes back and the vertical retrace of
                           Input Status 1 never loses its period;
  STATUS_FROM_REGISTERS=0  the control: the text comes back, but the retrace
                           follows the engines and its period is lost.

Simulation only; no fit, timing or physical-board claim."""
import argparse,hashlib,json,os,re,subprocess,time
from pathlib import Path
from check_profile import ROOT,verify

def main():
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--verilator',required=True,type=Path);p.add_argument('--make',required=True,type=Path)
    p.add_argument('--verilator-root',required=True,type=Path);p.add_argument('--output',required=True,type=Path)
    a=p.parse_args();m=verify();out=a.output.resolve()
    assert out.is_relative_to((ROOT/'build').resolve()) and not out.exists();out.mkdir(parents=True)
    sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
    env=dict(os.environ);env['VERILATOR_ROOT']=str(a.verilator_root.resolve())
    env['PATH']=str(a.make.resolve().parent)+os.pathsep+env['PATH']
    if os.name=='nt':env['PATH']='C:/msys64/usr/bin;'+env['PATH']
    top='blanked_mode_change_tb';bench=ROOT/f'tests/{top}.sv';files=[ROOT/e['path'] for e in m['sources']];jobs=[];results={}
    def run(folder,name,command):
        start=time.time()
        with (folder/name).open('wb') as log:
            r=subprocess.run(list(map(str,command)),cwd=folder,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=3000)
        jobs.append(dict(log=str((folder/name).relative_to(out)),exit_code=r.returncode,seconds=round(time.time()-start,3),sha256=sha(folder/name)))
        if r.returncode:raise RuntimeError((folder/name).read_text(errors='replace')[-4500:])
    for status in (1,0):
        folder=out/f'status{status}';folder.mkdir()
        run(folder,'verilate.log',[a.verilator,'--cc','-fno-inline-cfuncs','--exe','--main','--timing','--assert','-Wno-fatal',f'-GSTATUS={status}',
            '-Werror-PINMISSING','-Werror-UNDRIVEN','-Werror-MULTIDRIVEN','-Werror-LATCH',
            '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0','--top-module',top,'--Mdir','obj',*files,bench])
        run(folder,'build.log',[a.make,'-C','obj','-f',f'V{top}.mk','-j4'])
        run(folder,'simulation.log',[folder/'obj'/(f'V{top}'+('.exe' if os.name=='nt' else ''))])
        for f in (folder/'obj').iterdir():
            if f.is_file() and f.suffix in ('.gch','.o','.a','.d'):f.unlink()
        log=(folder/'simulation.log').read_text(errors='replace')
        found=re.findall(r'^(PASS|FAIL) ((?:change|status|control): .*)$',log,re.M)
        period=re.search(r'retrace period (\d+) to (\d+) clocks over (\d+) frames',log)
        assert len(found)==6 and all(s=='PASS' for s,_ in found) and 'PASS blanked mode change: 6 checks' in log and period,log[-3000:]
        results[f'STATUS_FROM_REGISTERS={status}']=dict(checks=[n for _,n in found],retrace_period_clocks=[int(period[1]),int(period[2])],frames=int(period[3]))
    result=dict(result='pass',scope='Simulation of palim_pvga1a_video; no fit, timing or physical-board claim',
        provenance_sha256=sha(ROOT/'provenance.json'),bench_sha256=sha(bench),runner_sha256=sha(Path(__file__)),results=results,jobs=jobs)
    (out/'result.json').write_bytes((json.dumps(result,indent=2)+'\n').encode())
    print('PASS blanked mode change: '+', '.join(f"{k} period {v['retrace_period_clocks'][0]} to {v['retrace_period_clocks'][1]} clocks" for k,v in results.items()))
if __name__=='__main__':main()
