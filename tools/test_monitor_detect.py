# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Qualify the monitor sense input and Feature Control (2026-11-28).

tests/monitor_detect_tb.sv compares three controllers under one stimulus: the
monitor_detect pin read as Input Status 0 bit 4 (MONITOR_DETECT_INPUT=1), the
default built-in comparator, and the board adapter
rtl/monitor/palim_pvga1a_monitor_detect.v driving the pin. It also checks
Feature Control at 3CAh/3BAh/3DAh.

  after   on the current sources: every check must pass, the "adapter"
          checks included;
  before  on the sources of the commit before the change (its entry in
          provenance.json:changes), with BEFORE_DETECT: every "corrected"
          check must fail and every "control" check pass.
Simulation only; no fit, timing or physical-board claim."""
import argparse,hashlib,json,os,re,subprocess,time
from pathlib import Path
from check_profile import PYTHON3,ROOT,verify

RECORD='verification/monitor-detect-20261128.json'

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
    bench=ROOT/'tests/monitor_detect_tb.sv';overlay=[ROOT/'rtl/monitor/palim_pvga1a_monitor_sense.v',ROOT/'rtl/monitor/palim_pvga1a_monitor_detect.v']
    commit=next(c for c in m['changes'] if c['record']==RECORD)['previous_commit'];jobs=[];results={}
    def run(folder,name,command,may_fail=False):
        start=time.time()
        with (folder/name).open('wb') as log:
            r=subprocess.run(list(map(str,command)),cwd=folder,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=6000)
        jobs.append(dict(log=str((folder/name).relative_to(out)),exit_code=r.returncode,seconds=round(time.time()-start,3),sha256=sha(folder/name)))
        if r.returncode and not may_fail:raise RuntimeError((folder/name).read_text(errors='replace')[-4500:])
        return r.returncode
    def simulate(name,top,files,flags=(),may_fail=False):
        folder=out/name;folder.mkdir()
        run(folder,'verilate.log',[a.verilator,'--cc','-fno-inline-cfuncs','--exe','--main','--timing','--assert','-Wno-fatal',*flags,
            '-Werror-PINMISSING','-Werror-UNDRIVEN','-Werror-MULTIDRIVEN','-Werror-LATCH',
            '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0','--top-module',top,'--Mdir','obj',*files])
        run(folder,'build.log',[a.make,'-C','obj','-f',f'V{top}.mk','-j4',PYTHON3])
        code=run(folder,'simulation.log',[folder/'obj'/(f'V{top}'+('.exe' if os.name=='nt' else ''))],may_fail)
        for f in (folder/'obj').iterdir():
            if f.is_file() and f.suffix in ('.gch','.o','.a','.d'):f.unlink()
        return code,(folder/'simulation.log').read_text(errors='replace')
    def checks(log):
        found=re.findall(r'^(PASS|FAIL) ((?:corrected|control): .*)$',log,re.M)
        assert found and len({n for _,n in found})==len(found),log[-3000:]
        return {n:s for s,n in found}
    current=[ROOT/e['path'] for e in m['sources']]
    show=lambda path:subprocess.run(['git','-C',str(ROOT),'show',f'{commit}:{path}'],capture_output=True,check=True).stdout
    old=json.loads(show('provenance.json'));folder=out/'before-sources';folder.mkdir();previous=[]
    for e in old['sources']:
        (folder/Path(e['path']).name).write_bytes(show(e['path']));previous.append(folder/Path(e['path']).name)
    code,log=simulate('after','monitor_detect_tb',current+overlay+[bench]);after=checks(log)
    assert code==0 and all(v=='PASS' for v in after.values()),log[-3000:]
    adapter=re.findall(r'^PASS adapter: ',log,re.M);assert adapter and not re.search(r'^FAIL adapter',log,re.M)
    code,log=simulate('before','monitor_detect_tb',previous+[bench],['-DBEFORE_DETECT'],may_fail=True);before=checks(log)
    assert set(before)==set(after),'the two runs did not reach the same checks'
    c=sorted(n for n in after if n.startswith('corrected'));k2=sorted(n for n in after if n.startswith('control'))
    wrong=[n for n in c if before[n]!='FAIL']+[n for n in k2 if before[n]!='PASS']
    assert c and k2 and code and not wrong,wrong
    results=dict(after_passed=len(after),adapter_checks=len(adapter),before_corrected_failing=len(c),before_control_passing=len(k2),reference_commit=commit)
    result=dict(result='pass',scope='Simulation of the 256 KiB profile; no fit, timing or physical-board claim',
        provenance_sha256=sha(ROOT/'provenance.json'),bench_sha256=sha(bench),runner_sha256=sha(Path(__file__)),
        results=results,jobs=jobs)
    (out/'result.json').write_bytes((json.dumps(result,indent=2)+'\n').encode())
    print(f"PASS monitor detect: {results['after_passed']} checks and {results['adapter_checks']} adapter checks pass; on {commit[:7]} the {results['before_corrected_failing']} corrected checks fail and the {results['before_control_passing']} control checks pass")
if __name__=='__main__':main()
