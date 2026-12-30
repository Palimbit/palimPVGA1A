# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Check that every value of the panning registers keeps the picture.

tests/panning_values_tb.sv writes AC13 in graphics and text modes, with the
values that the data sheet does not list, and CRT08 bits 6-5 in text. It runs on

  after             the current sources: every check must pass;
  after-capacity    the sources of profiles.json at 256 KiB: the same;
  after-monitor     the monitor top: the same;
  after-compact     the monitor top with SHARED_RASTER, COMPACT_DISPLAY and
                    COMPACT_HOST at 1: the same;
  before            the sources of the commit before the change (its entry in
                    provenance.json:changes): every "corrected" check must fail
                    and every "control" check pass;
  before-compact    the same sources in the compact build: the same;
  control-*         the current sources with one line broken: the checks named
                    in CONTROLS must fail, and no other.
--only NAME runs one of them. Simulation only; no fit, timing or
physical-board claim."""
import argparse,hashlib,json,os,re,subprocess,time
from pathlib import Path
from check_profile import PYTHON3,ROOT,verify

RECORD='verification/panning-values-20261225.json';TOP='panning_values_tb'
# Name: file, text, replacement, words of the checks that must fail.
CONTROLS={
    'text-bytes':('palim_pvga1a_text_plan.v',"{14'b0,saved_config[8*8+5+:2]}","16'b0",
        ('9 dots, 1 byte','9 dots, 2 bytes','9 dots, 3 bytes','split screen, 2 bytes','8 dots, 1 byte')),
    'odd-256':('palim_pvga1a_graphics_engine.v','horizontal_panning[0] && !graphics_mode[6]','horizontal_panning[0]',
        ('mode 13, AC13 = 3:','mode 13, AC13 = 15:')),
    'full-rate':('palim_pvga1a_graphics_engine.v','fine_pan[2:1]}:',"2'b0}:",('mode 5E, AC13 = 2:','mode 5E, AC13 = 6:','mode 5E, AC13 = 4 ')),
    'eight-dots':('palim_pvga1a_text_panning.v',"{1'b0,horizontal_panning[2:0]}",'horizontal_panning',('8 dots, AC13 = 11:',))}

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
        run(folder,'verilate.log',[a.verilator,'--cc','--exe','--main','--timing','--assert','-Wno-fatal','-fno-inline-cfuncs',*flags,
            '-Werror-PINMISSING','-Werror-UNDRIVEN','-Werror-MULTIDRIVEN','-Werror-LATCH',
            '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0','--top-module',TOP,'--Mdir','obj',*files,bench])
        run(folder,'build.log',[a.make,'-C','obj','-f',f'V{TOP}.mk','-j2',PYTHON3])
        code=run(folder,'simulation.log',[folder/'obj'/(f'V{TOP}'+('.exe' if os.name=='nt' else ''))],True)
        for f in (folder/'obj').iterdir():
            if f.is_file() and f.suffix in ('.gch','.o','.a','.d'):f.unlink()
        log=(folder/'simulation.log').read_text(errors='replace')
        found=re.findall(r'^(PASS|FAIL) ((?:corrected|control): .*)$',log,re.M)
        assert found and len({n for _,n in found})==len(found) and (code==0)==all(s=='PASS' for s,_ in found),log[-3000:]
        return {n:s for s,n in found},log
    current=[ROOT/e['path'] for e in m['sources']]
    capacity=[ROOT/n for n in json.loads((ROOT/'profiles.json').read_text())['sources']]
    TOP256='rtl/profile256/palim_pvga1a_video.v'
    monitor=[ROOT/'rtl/monitor/palim_pvga1a_video.v' if f==ROOT/TOP256 else f for f in current]+[ROOT/'rtl/monitor/palim_pvga1a_monitor_sense.v']
    names={}
    wanted=lambda n:a.only in (None,n)
    def split(name,seen,log):
        names[name]=set(seen);c=[n for n in seen if n.startswith('corrected')];k=[n for n in seen if n.startswith('control')]
        wrong=[n for n in c if seen[n]!='FAIL']+[n for n in k if seen[n]!='PASS'];assert c and k and not wrong,(name,wrong,log[-1500:])
        return dict(corrected_failing=len(c),control_passing=len(k))
    for name,files,flags in (('after',current,()),('after-capacity',capacity,()),('after-monitor',monitor,()),('after-compact',monitor,('-DCOMPACT',))):
        if not wanted(name):continue
        seen,log=simulate(name,files,flags);names[name]=set(seen)
        assert all(v=='PASS' for v in seen.values()),name+': '+', '.join(n for n,v in seen.items() if v!='PASS')+log[-1500:]
        results[name]=dict(passed=len(seen))
    for name,flags in (('before',()),('before-compact',('-DCOMPACT',))):
        if not wanted(name):continue
        show=lambda path:subprocess.run(['git','-C',str(ROOT),'show',f'{commit}:{path}'],capture_output=True,check=True).stdout
        folder=out/(name+'-sources');folder.mkdir();previous=[]
        for e in json.loads(show('provenance.json'))['sources']:
            (folder/Path(e['path']).name).write_bytes(show(e['path']));previous.append(folder/Path(e['path']).name)
        results[name]=dict(split(name,*simulate(name,previous,flags)),reference_commit=commit)
    for name,(file,old,new,words) in CONTROLS.items():
        if not wanted('control-'+name):continue
        folder=out/('control-'+name);folder.mkdir();files=[]
        for f in current:
            if f.name==file:
                text=f.read_bytes().decode();assert text.count(old)==1,name
                (folder/file).write_bytes(text.replace(old,new).encode());f=folder/file
            files.append(f)
        seen,log=simulate('control-'+name,files);names['control-'+name]=set(seen);failed=sorted(n for n,v in seen.items() if v=='FAIL')
        expected=sorted(n for n in seen if n.startswith('corrected') and 'sync' not in n and any(w in n for w in words))
        assert expected and failed==expected,(name,failed,log[-1500:]);results['control-'+name]=dict(failed=failed)
    assert results and len({frozenset(n) for n in names.values()})==1,'the runs did not reach the same checks'
    result=dict(result='pass',scope='Simulation; no fit, timing or physical-board claim',provenance_sha256=sha(ROOT/'provenance.json'),
        bench_sha256=sha(bench),runner_sha256=sha(Path(__file__)),results=results,jobs=jobs)
    (out/'result.json').write_bytes((json.dumps(result,indent=2)+'\n').encode())
    print('PASS panning values: '+', '.join(results))
if __name__=='__main__':main()
