# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Check the pixel-period hold of 2026-11-28 before and after.

The authored regression tests/palim_pvga1a_video_tb.sv runs with the checker
tests/pixel_hold_check.sv bound into it, twice:

  after    on the current sources: every check must pass.
  before   on the sources of the commit before the change, read from its
           entry in provenance.json:changes: the regression must still pass,
           every check named "corrected" must fail and every check named
           "control" must pass.
           Needs that commit in the local Git history.

Simulation only; no fit, timing or physical-board claim."""
import argparse,hashlib,json,os,re,subprocess,time
from pathlib import Path
from check_profile import PYTHON3,ROOT,verify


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
    bench=ROOT/'tests/pixel_hold_check.sv';top='palim_pvga1a_video_tb'
    commit=next(c for c in m['changes'] if c['record']=='verification/pixel-hold-20261128.json')['previous_commit'];jobs=[];results={}
    def run(folder,name,command,may_fail=False):
        start=time.time()
        with (folder/name).open('wb') as log:
            r=subprocess.run(list(map(str,command)),cwd=folder,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=3000)
        jobs.append(dict(log=str((folder/name).relative_to(out)),exit_code=r.returncode,seconds=round(time.time()-start,3),sha256=sha(folder/name)))
        if r.returncode and not may_fail:raise RuntimeError((folder/name).read_text(errors='replace')[-4500:])
        return r.returncode
    def simulate(name,files,may_fail=False):
        folder=out/name;folder.mkdir()
        run(folder,'verilate.log',[a.verilator,'--cc','-fno-inline-cfuncs','--exe','--main','--timing','--assert','-Wno-fatal',
            '-Werror-PINMISSING','-Werror-UNDRIVEN','-Werror-MULTIDRIVEN','-Werror-LATCH',
            '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0','--top-module',top,'--Mdir','obj',*files,bench])
        run(folder,'build.log',[a.make,'-C','obj','-f',f'V{top}.mk','-j4',PYTHON3])
        code=run(folder,'simulation.log',[folder/'obj'/(f'V{top}'+('.exe' if os.name=='nt' else ''))],may_fail)
        for f in (folder/'obj').iterdir():
            if f.is_file() and f.suffix in ('.gch','.o','.a','.d'):f.unlink()
        log=(folder/'simulation.log').read_text(errors='replace')
        checks=[(st,re.sub(r' \(.*\)$','',n)) for st,n in re.findall(r'^(PASS|FAIL) ((?:corrected|control): .*)$',log,re.M)]
        assert checks and len({n for _,n in checks})==len(checks),log[-3000:]
        return code,{n:s for s,n in checks},log
    code,after,log=simulate('after',[ROOT/e['path'] for e in m['sources']+m['tests']])
    assert code==0 and all(s=='PASS' for s in after.values()) and 'PASS MiSTer shared text/graphics' in log
    corrected=sorted(n for n in after if n.startswith('corrected'));control=sorted(n for n in after if n.startswith('control'))
    assert corrected and control
    results['after']=dict(passed=len(after),failed=0)
    show=lambda path:subprocess.run(['git','-C',str(ROOT),'show',f'{commit}:{path}'],capture_output=True,check=True).stdout
    old=json.loads(show('provenance.json'));folder=out/'before-sources';folder.mkdir();previous=[]
    for e in old['sources']+old['tests']:
        (folder/Path(e['path']).name).write_bytes(show(e['path']));previous.append(folder/Path(e['path']).name)
    code,before,log=simulate('before',previous)
    assert 'PASS MiSTer shared text/graphics' in log,'the regression itself must pass on the earlier sources'
    assert set(before)==set(after),'the two runs did not reach the same checks'
    wrong=[n for n in corrected if before[n]!='FAIL']+[n for n in control if before[n]!='PASS']
    assert not wrong,wrong
    results['before']=dict(reference_commit=commit,corrected_checks_failing=len(corrected),control_checks_passing=len(control))
    result=dict(result='pass',scope='Simulation of the 256 KiB profile; no fit, timing or physical-board claim',
        provenance_sha256=sha(ROOT/'provenance.json'),bench_sha256=sha(bench),runner_sha256=sha(Path(__file__)),
        corrected_checks=corrected,control_checks=control,results=results,jobs=jobs)
    (out/'result.json').write_bytes((json.dumps(result,indent=2)+'\n').encode())
    print(f'PASS pixel-period hold: {len(after)} checks pass on the current sources; on {commit[:7]} the {len(corrected)} corrected checks fail and the {len(control)} control checks pass')
if __name__=='__main__':main()
