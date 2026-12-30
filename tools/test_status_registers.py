# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Qualify STATUS_FROM_REGISTERS (2026-11-28).

tests/status_registers_tb.sv programs CRTC layouts that no display engine
accepts and compares Input Status 1 with timing computed from the register
descriptions. It is run:

  after           on the current sources with STATUS_FROM_REGISTERS=1:
                  every check must pass;
  after-external  the same with EXTERNAL_DOT_ENABLE=1 and dot_ce on every clk;
  before          on the sources of the commit before the change (its entry
                  in provenance.json:changes), with BEFORE_STATUS: every
                  "corrected" check must fail, every "control" check pass.

The job aligned runs the authored regression tests/palim_pvga1a_video_tb.sv
with STATUS_FROM_REGISTERS=1 (the whole regression must pass). It counts the
clocks of a running engine on which the register status and the engine's
own CRTC count (display enable, vertical retrace) differ.
Simulation only; no fit, timing or physical-board claim."""
import argparse,hashlib,json,os,re,subprocess,time
from pathlib import Path
from check_profile import PYTHON3,ROOT,verify

RECORD='verification/status-from-registers-20261128.json'
DUT='palim_pvga1a_video dut(.*);'
# The register count is compared with the running engine's own CRTC count
# (its timing module), which takes start address and panning: display enable
# and vertical retrace, the latter with the polarity of Miscellaneous Output 7.
MONITOR=('\n longint status_running=0,status_active_differs=0,status_retrace_differs=0;\n'
         ' wire engine_count_visible=dut.selected_graphics?dut.graphics_engine.timing.visible:dut.text_engine.timing.visible;\n'
         ' wire engine_count_vsync=dut.selected_graphics?dut.graphics_engine.timing.vsync:dut.text_engine.timing.vsync;\n'
         ' always @(posedge clk)if(configured && dut.state==4)begin status_running++;\n'
         '  if(dut.status_active!==engine_count_visible)status_active_differs++;\n'
         '  if(dut.status_retrace!==(dut.saved_misc[7]?!engine_count_vsync:engine_count_vsync))status_retrace_differs++;end\n'
         ' final $display("STATUS running=%0d active_differs=%0d retrace_differs=%0d",status_running,status_active_differs,status_retrace_differs);\n')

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
    bench=ROOT/'tests/status_registers_tb.sv'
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
    code,log=simulate('after','status_registers_tb',current+[bench]);after=checks(log)
    assert code==0 and all(s=='PASS' for s in after.values()),log[-3000:]
    code,log=simulate('after-external','status_registers_tb',current+[bench],['-GEXTERNAL=1']);external=checks(log)
    assert code==0 and external==after,log[-3000:]
    corrected=sorted(n for n in after if n.startswith('corrected'));control=sorted(n for n in after if n.startswith('control'))
    assert corrected and control
    results['after']=dict(passed=len(after),failed=0);results['after-external']=dict(passed=len(external),failed=0)
    show=lambda path:subprocess.run(['git','-C',str(ROOT),'show',f'{commit}:{path}'],capture_output=True,check=True).stdout
    old=json.loads(show('provenance.json'));folder=out/'before-sources';folder.mkdir();previous=[]
    for e in old['sources']:
        (folder/Path(e['path']).name).write_bytes(show(e['path']));previous.append(folder/Path(e['path']).name)
    code,log=simulate('before','status_registers_tb',previous+[bench],['-DBEFORE_STATUS'],may_fail=True);before=checks(log)
    assert set(before)==set(after),'the two runs did not reach the same checks'
    wrong=[n for n in corrected if before[n]!='FAIL']+[n for n in control if before[n]!='PASS']
    assert code and not wrong,wrong
    results['before']=dict(reference_commit=commit,corrected_checks_failing=len(corrected),control_checks_passing=len(control))
    s=(ROOT/'tests/palim_pvga1a_video_tb.sv').read_text().replace('\r\n','\n');assert s.count(DUT)==1
    folder=out/'aligned-bench';folder.mkdir()
    (folder/'aligned_tb.sv').write_text(s.replace(DUT,'palim_pvga1a_video #(.STATUS_FROM_REGISTERS(1)) dut(.*);'+MONITOR))
    code,log=simulate('aligned','palim_pvga1a_video_tb',current+[folder/'aligned_tb.sv',ROOT/'tests/palim_pvga1a_video_memory.sv'])
    assert code==0 and 'PASS MiSTer shared text/graphics' in log,log[-3000:]
    running,active,retrace=map(int,re.search(r'STATUS running=(\d+) active_differs=(\d+) retrace_differs=(\d+)',log).groups())
    results['aligned']=dict(regression='pass',running_clocks=running,active_differs=active,retrace_differs=retrace)
    result=dict(result='pass',scope='Simulation of the 256 KiB profile; no fit, timing or physical-board claim',
        provenance_sha256=sha(ROOT/'provenance.json'),bench_sha256=sha(bench),runner_sha256=sha(Path(__file__)),
        corrected_checks=corrected,control_checks=control,results=results,jobs=jobs)
    (out/'result.json').write_bytes((json.dumps(result,indent=2)+'\n').encode())
    print(f'PASS status from registers: {len(after)} checks pass, also with the external dot enable; on {commit[:7]} the {len(corrected)} corrected checks fail and the {len(control)} control checks pass; '
          f'regression passes with the option ({active} of {running} running clocks differ in display enable, {retrace} in retrace)')
if __name__=='__main__':main()
