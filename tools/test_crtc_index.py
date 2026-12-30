# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Check the addresses of the CRT controller outside 00h-18h.

tests/crtc_index_tb.sv runs in Icarus on the current sources, on the monitor
top, with SHARED_RASTER, COMPACT_DISPLAY and COMPACT_HOST at 1 (every check
must pass) and on the previous line of the address register, plain and compact
(every "corrected" check must fail and every "control" check pass).
Simulation only; no fit, timing or physical-board claim."""
import argparse,os,re,subprocess
from pathlib import Path
from check_profile import ROOT,verify

FILE='palim_pvga1a_crtc_regs.v'
NEW="index<=|req_wdata[7:5]?5'h1f:req_wdata[4:0];"
OLD='index<=req_wdata[4:0];'

def main():
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--iverilog',required=True,type=Path);p.add_argument('--vvp',required=True,type=Path)
    p.add_argument('--output',required=True,type=Path);a=p.parse_args();m=verify()
    out=a.output.resolve();assert not out.exists();out.mkdir(parents=True)
    env=dict(os.environ);env['PATH']=str(a.iverilog.resolve().parent)+os.pathsep+env['PATH']
    current=[ROOT/e['path'] for e in m['sources']]
    monitor=[ROOT/'rtl/monitor/palim_pvga1a_video.v' if f==ROOT/'rtl/profile256/palim_pvga1a_video.v' else f for f in current]+[ROOT/'rtl/monitor/palim_pvga1a_monitor_sense.v']
    text=next(f for f in current if f.name==FILE).read_text(encoding='utf-8');assert text.count(NEW)==1
    (out/FILE).write_text(text.replace(NEW,OLD),encoding='utf-8',newline='\n')
    before=lambda files:[out/FILE if f.name==FILE else f for f in files]
    names=set()
    for name,files,flags,broken in (('after',current,[],False),('after-monitor',monitor,[],False),('after-compact',monitor,['-DCOMPACT'],False),
            ('before',before(current),[],True),('before-compact',before(monitor),['-DCOMPACT'],True)):
        exe=out/(name+'.vvp')
        r=subprocess.run([str(a.iverilog),'-g2012',*flags,'-s','crtc_index_tb','-o',str(exe),*map(str,files),str(ROOT/'tests/crtc_index_tb.sv')],env=env,capture_output=True,text=True)
        assert r.returncode==0,r.stderr[-3000:]
        r=subprocess.run([str(a.vvp),'-n',str(exe)],env=env,capture_output=True,text=True,timeout=600);log=r.stdout+r.stderr
        (out/(name+'.log')).write_text(log,encoding='utf-8')
        seen={n:s for s,n in re.findall(r'^(PASS|FAIL) ((?:corrected|control): .*)$',log,re.M)}
        assert seen and re.search(r'^CRTC_INDEX_(PASS|FAIL)',log,re.M),log[-2000:]
        assert not names or names==set(seen),name;names=set(seen)
        wrong=[n for n,s in seen.items() if s!=('FAIL' if broken and n.startswith('corrected') else 'PASS')]
        assert not wrong,(name,wrong)
        print(name,'as expected,',len(seen),'checks',flush=True)
    print('PASS CRT controller addresses')
if __name__=='__main__':main()
