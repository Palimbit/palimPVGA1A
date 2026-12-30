# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Check that every source selection elaborates in Icarus Verilog.

Icarus refuses a net that is used before its declaration, which other tools
accept. The check compiles:

  profile256          the sources of provenance.json, top palim_pvga1a_video,
                      again with every module as a root, and with
                      COMPACT_DISPLAY=1;
  capacity-N          the 49 sources of profiles.json at 256, 512 and 1024 KiB,
                      top palim_pvga1a_video, and once with every module as a
                      root;
  monitor-*           each list with the top replaced as monitor-overlay.json
                      says, plus the monitor-sense modules;
  negative control    the profile256 sources with the text engine of the
                      commit before the declaration-order change (read from
                      its entry in provenance.json:changes) must be refused.
                      Needs that commit in the local Git history.

Elaboration only; no simulation, fit or timing claim."""
import argparse,hashlib,json,subprocess
from pathlib import Path
from check_profile import ROOT,verify

RECORD='verification/iverilog-mda-20261221.json'
TEXT_ENGINE='rtl/profile256/palim_pvga1a_text_engine.v'
MONITOR=['rtl/monitor/palim_pvga1a_monitor_sense.v','rtl/monitor/palim_pvga1a_monitor_detect.v']

def main():
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--iverilog',required=True,type=Path);p.add_argument('--output',required=True,type=Path)
    a=p.parse_args();m=verify();out=a.output.resolve()
    assert out.is_relative_to((ROOT/'build').resolve()) and not out.exists();out.mkdir(parents=True)
    sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
    profile=[e['path'] for e in m['sources']]
    capacity=json.loads((ROOT/'profiles.json').read_text())['sources']
    wrappers=json.loads((ROOT/'monitor-overlay.json').read_text())['replacement_wrappers']
    commit=next(c for c in m['changes'] if c['record']==RECORD)['previous_commit']
    cases=[]
    def compile(name,files,top=None,parameters=(),refused=False):
        log=out/(name+'.log')
        command=[str(a.iverilog.resolve()),'-g2012','-o',str(out/(name+'.vvp'))]
        if top:command+=['-s',top]
        command+=[f'-P{top}.{k}={v}' for k,v in parameters]+[str(f if Path(f).is_absolute() else ROOT/f) for f in files]
        with log.open('wb') as f:r=subprocess.run(command,cwd=out,stdout=f,stderr=subprocess.STDOUT,timeout=600)
        text=log.read_text(errors='replace')
        if refused:assert r.returncode!=0 and 'declaration after use' in text,(name,text[-2000:])
        else:assert r.returncode==0,(name,text[-3000:])
        if (out/(name+'.vvp')).exists():(out/(name+'.vvp')).unlink()
        cases.append(dict(name=name,top=top or 'all roots',parameters=dict(parameters),expected_refused=refused,exit_code=r.returncode,log_sha256=sha(log)))
    compile('profile256',profile,'palim_pvga1a_video')
    compile('profile256-all-roots',profile)
    compile('profile256-compact',profile,'palim_pvga1a_video',[('COMPACT_DISPLAY',1)])
    for size in (262144,524288,1048576):
        compile(f'capacity-{size}',capacity,'palim_pvga1a_video',[('MEMORY_BYTES',size)])
    compile('capacity-all-roots',capacity)
    for name,files in (('monitor-profile256',profile),('monitor-capacity',capacity)):
        replaced=[wrappers.get(f,f) for f in files]
        assert replaced!=files
        compile(name,replaced+MONITOR,'palim_pvga1a_video')
    before=out/'before-sources';before.mkdir()
    old=before/Path(TEXT_ENGINE).name
    text=subprocess.run(['git','-C',str(ROOT),'show',f'{commit}:{TEXT_ENGINE}'],capture_output=True,check=True).stdout
    # The current top passes COMPACT_DISPLAY, which that engine did not have yet.
    head=b'parameter PR1_ADDRESSING_ONLY=0) (';assert text.count(head)==1
    old.write_bytes(text.replace(head,b'parameter PR1_ADDRESSING_ONLY=0,parameter COMPACT_DISPLAY=0) ('))
    compile('negative-control-before',[str(old) if f==TEXT_ENGINE else f for f in profile],'palim_pvga1a_video',refused=True)
    version=subprocess.run([str(a.iverilog.resolve()),'-V'],capture_output=True,text=True).stdout.splitlines()[0]
    (out/'result.json').write_bytes((json.dumps(dict(result='pass',iverilog=version,reference_commit=commit,
        sources={f:sha(ROOT/f) for f in sorted(set(profile)|set(capacity)|set(wrappers.values())|set(MONITOR))},
        cases=cases,runner_sha256=sha(Path(__file__))),indent=2)+'\n').encode())
    print(f'PASS: {len(cases)-1} Icarus elaborations; the text engine of {commit[:7]} is refused')
if __name__=='__main__':main()
