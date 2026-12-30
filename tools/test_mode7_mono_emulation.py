# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Check Attribute Mode Control bit 1 (mono emulation) in 80x25 nine-dot text.

tests/mode7_mono_emulation_tb.sv drives palim_pvga1a_video with the 256 KiB
sources and is run four times:

  after             Verilator, current sources: every check must pass.
  after-capacity    Verilator, the capacity sources (profiles.json) at
                    256 KiB: every check must pass.
  after-icarus      Icarus Verilog, current sources: every check must pass
                    (also shows that the sources elaborate in Icarus).
  before            Verilator, every source of the commit before the change
                    (read from its entry in provenance.json:changes), where mono emulation is refused
                    by default: every check named "mono" must fail and every
                    check named "control" must pass. Needs that commit in the
                    local Git history.

Simulation only; no fit, timing or physical-board claim."""
import argparse,hashlib,json,os,re,subprocess,time
from pathlib import Path
from check_profile import PYTHON3,ROOT,verify

RECORD='verification/iverilog-mda-20261221.json'

def main():
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--verilator',required=True,type=Path);p.add_argument('--make',required=True,type=Path)
    p.add_argument('--verilator-root',required=True,type=Path)
    p.add_argument('--iverilog',required=True,type=Path);p.add_argument('--vvp',required=True,type=Path)
    p.add_argument('--output',required=True,type=Path)
    a=p.parse_args();m=verify();out=a.output.resolve()
    assert out.is_relative_to((ROOT/'build').resolve()) and not out.exists();out.mkdir(parents=True)
    sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
    env=dict(os.environ);env['VERILATOR_ROOT']=a.verilator_root.resolve().as_posix()
    env['PATH']=str(a.make.resolve().parent)+os.pathsep+env['PATH']
    if os.name=='nt':env['PATH']='C:/msys64/usr/bin;'+env['PATH']
    bench=ROOT/'tests/mode7_mono_emulation_tb.sv';top='mode7_mono_emulation_tb'
    sources=[ROOT/e['path'] for e in m['sources']]
    capacity=[ROOT/n for n in json.loads((ROOT/'profiles.json').read_text())['sources']]
    commit=next(c for c in m['changes'] if c['record']==RECORD)['previous_commit'];jobs=[];results={}
    def run(folder,name,command,may_fail=False):
        start=time.time()
        with (folder/name).open('wb') as log:
            r=subprocess.run(list(map(str,command)),cwd=folder,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=3000)
        jobs.append(dict(log=str((folder/name).relative_to(out)),exit_code=r.returncode,seconds=round(time.time()-start,3),sha256=sha(folder/name)))
        if r.returncode and not may_fail:raise RuntimeError((folder/name).read_text(errors='replace')[-4500:])
        return r.returncode
    def checks(folder):
        log=(folder/'simulation.log').read_text(errors='replace')
        found=re.findall(r'^(PASS|FAIL) ((?:mono|control): .*)$',log,re.M)
        assert found and len({n for _,n in found})==len(found),log[-3000:]
        return {n:s for s,n in found},log
    def verilate(name,files,may_fail=False):
        folder=out/name;folder.mkdir()
        run(folder,'verilate.log',[a.verilator,'--cc','-fno-inline-cfuncs','--exe','--main','--timing','--assert','-Wno-fatal',
            '-Werror-PINMISSING','-Werror-UNDRIVEN','-Werror-MULTIDRIVEN','-Werror-LATCH',
            '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0','--top-module',top,'--Mdir','obj',*files,bench])
        run(folder,'build.log',[a.make,'-C','obj','-f',f'V{top}.mk','-j4',PYTHON3])
        code=run(folder,'simulation.log',[folder/'obj'/(f'V{top}'+('.exe' if os.name=='nt' else ''))],may_fail)
        for f in (folder/'obj').iterdir():
            if f.is_file() and f.suffix in ('.gch','.o','.a','.d'):f.unlink()
        return (code,)+checks(folder)
    def icarus(name,files):
        folder=out/name;folder.mkdir()
        run(folder,'compile.log',[a.iverilog,'-g2012','-s',top,'-o','bench.vvp',*files,bench])
        code=run(folder,'simulation.log',[a.vvp,'-n','bench.vvp'])
        (folder/'bench.vvp').unlink()
        return (code,)+checks(folder)
    def all_pass(name,result):
        code,found,log=result
        assert code==0 and all(s=='PASS' for s in found.values()) and f'PASS mode 7 mono emulation: {len(found)} checks' in log,name
        results[name]=dict(passed=len(found),failed=0)
        return found
    after=all_pass('after',verilate('after',sources))
    mono=sorted(n for n in after if n.startswith('mono'));control=sorted(n for n in after if n.startswith('control'))
    assert mono and control
    assert set(all_pass('after-capacity',verilate('after-capacity',capacity)))==set(after)
    assert set(all_pass('after-icarus',icarus('after-icarus',sources)))==set(after)
    show=lambda path:subprocess.run(['git','-C',str(ROOT),'show',f'{commit}:{path}'],capture_output=True,check=True).stdout
    folder=out/'before-sources';folder.mkdir()
    old=json.loads(show('provenance.json'));previous=[]
    for e in old['sources']:
        previous.append(folder/Path(e['path']).name);previous[-1].write_bytes(show(e['path']))
    code,before,log=verilate('before',previous,may_fail=True)
    assert set(before)==set(after),'the runs did not reach the same checks'
    wrong=[n for n in mono if before[n]!='FAIL']+[n for n in control if before[n]!='PASS']
    assert code and not wrong,wrong
    results['before']=dict(reference_commit=commit,mono_checks_failing=len(mono),control_checks_passing=len(control))
    result=dict(result='pass',scope='Simulation of palim_pvga1a_video; no fit, timing or physical-board claim',
        provenance_sha256=sha(ROOT/'provenance.json'),bench_sha256=sha(bench),runner_sha256=sha(Path(__file__)),
        mono_checks=mono,control_checks=control,results=results,jobs=jobs)
    (out/'result.json').write_bytes((json.dumps(result,indent=2)+'\n').encode())
    print(f'PASS mode 7 mono emulation: {len(after)} checks pass on the current sources (Verilator, capacity sources, Icarus); on {commit[:7]} the {len(mono)} mono checks fail and the {len(control)} control checks pass')
if __name__=='__main__':main()
