# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Check chain-4 and doubleword addressing over the whole display memory.

tests/chain4_banks_tb.sv runs on

  after             the current sources: every check must pass;
  after-capacity    the sources of profiles.json at 256 KiB: the same;
  after-monitor     the monitor top: the same;
  after-compact     the monitor top with SHARED_RASTER, COMPACT_DISPLAY and
                    COMPACT_HOST at 1: the same;
  after-addressing  PR1_ADDRESSING_ONLY=1 and PR0_SEVEN_BIT_OFFSET=1: the same,
                    and the 512 KiB and 1 MiB organizations;
  before            the sources of the commit before the change (its entry in
                    provenance.json:changes): every "corrected" check must fail
                    and every "control" check pass, with the same text frame;
  control-*         the current sources with one line broken: the checks named
                    in CONTROLS must fail, and no other.
--only NAME runs one of them. Simulation only; no fit, timing or
physical-board claim."""
import argparse,hashlib,json,os,re,subprocess,time
from pathlib import Path
from check_profile import PYTHON3,ROOT,verify

RECORD='verification/chain4-banks-20261225.json';TOP='chain4_banks_tb'
DISPLAY=('palim_pvga1a_display_address.v',"active_pr1==0 ? 2'b0 : formatted[1:0];")
CPU=('palim_pvga1a_cpu_decode.v',"pr1[7:6]==0 ? 2'b0 : cpu_ma[1:0];")
FRAMES={'corrected: mode 13, PR1 = 40, start 3000: goes on after 64 KiB','corrected: mode 5E, PR1 = 40: a frame of 256,000 bytes',
    'corrected: mode 5E, PR1 = 40, start 4002: returns to 0 after 256 KiB'}
# Name: file, text, replacement, checks that must fail.
CONTROLS={
    'display':(*DISPLAY,"2'b0;",FRAMES),
    'display-order':(*DISPLAY,"active_pr1==0 ? 2'b0 : {formatted[0],formatted[1]};",FRAMES),
    'display-ibm':(*DISPLAY,'formatted[1:0];',{'control: mode 13, PR1 = 00','control: mode 13, PR1 = 00, start 3000: returns to 0 after 64 KiB','control: mode 5E, PR1 = 00: repeats after 64 KiB'}),
    'cpu':(*CPU,"2'b0;",None),
    'cpu-order':(*CPU,"pr1[7:6]==0 ? 2'b0 : {cpu_ma[0],cpu_ma[1]};",None),
    'cpu-ibm':(*CPU,'cpu_ma[1:0];',{'control: chain-4, PR1 = 00: every bank is the same 64 KiB'})}

def main():
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--verilator',required=True,type=Path);p.add_argument('--make',required=True,type=Path)
    p.add_argument('--verilator-root',required=True,type=Path);p.add_argument('--output',required=True,type=Path)
    p.add_argument('--only');a=p.parse_args();m=verify();out=a.output.resolve()
    assert out.is_relative_to((ROOT/'build').resolve()) and not out.exists();out.mkdir(parents=True)
    sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
    env=dict(os.environ);env['VERILATOR_ROOT']=a.verilator_root.resolve().as_posix()
    env['PATH']=str(a.make.resolve().parent)+os.pathsep+env['PATH']
    if os.name=='nt':env['PATH']='C:/msys64/usr/bin;'+env['PATH']
    bench=ROOT/f'tests/{TOP}.sv';jobs=[];results={}
    commit=next(c for c in m['changes'] if c['record']==RECORD)['previous_commit']
    def run(folder,name,command,may_fail=False):
        start=time.time()
        with (folder/name).open('wb') as log:
            r=subprocess.run(list(map(str,command)),cwd=folder,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=9000)
        jobs.append(dict(log=str((folder/name).relative_to(out)),exit_code=r.returncode,seconds=round(time.time()-start,3),sha256=sha(folder/name)))
        if r.returncode and not may_fail:raise RuntimeError((folder/name).read_text(errors='replace')[-4500:])
        return r.returncode
    def simulate(name,files,flags=()):
        folder=out/name;folder.mkdir(exist_ok=True)
        run(folder,'verilate.log',[a.verilator,'--cc','-fno-inline-cfuncs','--exe','--main','--timing','--assert','-Wno-fatal',*flags,
            '-Werror-PINMISSING','-Werror-UNDRIVEN','-Werror-MULTIDRIVEN','-Werror-LATCH',
            '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0','--top-module',TOP,'--Mdir','obj',*files,bench])
        run(folder,'build.log',[a.make,'-C','obj','-f',f'V{TOP}.mk','-j2',PYTHON3])
        code=run(folder,'simulation.log',[folder/'obj'/(f'V{TOP}'+('.exe' if os.name=='nt' else ''))],True)
        for f in (folder/'obj').iterdir():
            if f.is_file() and f.suffix in ('.gch','.o','.a','.d'):f.unlink()
        log=(folder/'simulation.log').read_text(errors='replace')
        found=re.findall(r'^(PASS|FAIL) ((?:corrected|control): .*)$',log,re.M)
        assert found and len({n for _,n in found})==len(found) and (code==0)==all(s=='PASS' for s,_ in found),log[-3000:]
        text=re.search(r'^HASH .*: (\w+)$',log,re.M);assert text,log[-3000:]
        return {n:s for s,n in found},text[1],log
    current=[ROOT/e['path'] for e in m['sources']]
    capacity=[ROOT/n for n in json.loads((ROOT/'profiles.json').read_text())['sources']]
    monitor=[ROOT/'rtl/monitor/palim_pvga1a_video.v' if f==ROOT/'rtl/profile256/palim_pvga1a_video.v' else f for f in current]+[ROOT/'rtl/monitor/palim_pvga1a_monitor_sense.v']
    names={};texts={}
    wanted=lambda n:a.only in (None,n)
    for name,files,flags in (('after',current,()),('after-capacity',capacity,()),('after-monitor',monitor,()),('after-compact',monitor,('-DCOMPACT',)),('after-addressing',current,('-DADDRESSING',))):
        if not wanted(name):continue
        seen,texts[name],log=simulate(name,files,flags);names[name]=set(seen)
        assert all(v=='PASS' for v in seen.values()),name+': '+', '.join(n for n,v in seen.items() if v!='PASS')+log[-1500:]
        results[name]=dict(passed=len(seen))
    if wanted('before'):
        show=lambda path:subprocess.run(['git','-C',str(ROOT),'show',f'{commit}:{path}'],capture_output=True,check=True).stdout
        folder=out/'before-sources';folder.mkdir();previous=[]
        for e in json.loads(show('provenance.json'))['sources']:
            (folder/Path(e['path']).name).write_bytes(show(e['path']));previous.append(folder/Path(e['path']).name)
        seen,texts['before'],log=simulate('before',previous);names['before']=set(seen)
        c=[n for n in seen if n.startswith('corrected')];k=[n for n in seen if n.startswith('control')]
        wrong=[n for n in c if seen[n]!='FAIL']+[n for n in k if seen[n]!='PASS'];assert c and k and not wrong,wrong
        results['before']=dict(corrected_failing=len(c),control_passing=len(k),reference_commit=commit)
    for name,(file,old,new,expected) in CONTROLS.items():
        if not wanted('control-'+name):continue
        folder=out/('control-'+name);folder.mkdir();files=[]
        for f in current:
            if f.name==file:
                text=f.read_text(encoding='utf-8');assert text.count(old)==1,name
                (folder/file).write_text(text.replace(old,new),encoding='utf-8',newline='\n');f=folder/file
            files.append(f)
        seen,_,log=simulate('control-'+name,files);failed={n for n,v in seen.items() if v=='FAIL'}
        assert failed==expected if expected else failed and 'corrected: chain-4, PR1 = 40: byte A is plane A1-A0 of word A17-A2' in failed,(name,sorted(failed))
        results['control-'+name]=dict(failed=sorted(failed))
    same={n for n in names if n!='after-addressing'}
    assert len({frozenset(names[n]) for n in same})<=1,'the runs did not reach the same checks'
    assert len(set(texts.values()))<=1 or a.only,texts
    result=dict(result='pass',scope='Simulation; no fit, timing or physical-board claim',provenance_sha256=sha(ROOT/'provenance.json'),
        bench_sha256=sha(bench),runner_sha256=sha(Path(__file__)),text_frame=texts,results=results,jobs=jobs)
    (out/'result.json').write_bytes((json.dumps(result,indent=2)+'\n').encode())
    print('PASS chain-4 banks: '+', '.join(results))
if __name__=='__main__':main()
