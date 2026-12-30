# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Check the scan_config output (2026-11-28).

The authored regression tests/palim_pvga1a_video_tb.sv runs with the checker
tests/scan_config_check.sv bound into it. The checker keeps its own copy of
the registers from the host writes and compares scan_config with it at each
configuration. On every pixel enable it compares the window and border bits
and raster_x/raster_y with the running engine. The regression and both checks
must pass. Simulation only; no fit, timing or physical-board claim."""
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
    bench=ROOT/'tests/scan_config_check.sv';top='palim_pvga1a_video_tb';jobs=[]
    def run(name,command):
        start=time.time()
        with (out/name).open('wb') as log:
            r=subprocess.run(list(map(str,command)),cwd=out,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=6000)
        jobs.append(dict(log=name,exit_code=r.returncode,seconds=round(time.time()-start,3),sha256=sha(out/name)))
        if r.returncode:raise RuntimeError((out/name).read_text(errors='replace')[-4500:])
    run('verilate.log',[a.verilator,'--cc','-fno-inline-cfuncs','--exe','--main','--timing','--assert','-Wno-fatal',
        '-Werror-PINMISSING','-Werror-UNDRIVEN','-Werror-MULTIDRIVEN','-Werror-LATCH',
        '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0','--top-module',top,'--Mdir','obj',
        *[ROOT/e['path'] for e in m['sources']+m['tests']],bench])
    run('build.log',[a.make,'-C','obj','-f',f'V{top}.mk','-j4',PYTHON3])
    run('simulation.log',[out/'obj'/(f'V{top}'+('.exe' if os.name=='nt' else ''))])
    for f in (out/'obj').iterdir():
        if f.is_file() and f.suffix in ('.gch','.o','.a','.d'):f.unlink()
    log=(out/'simulation.log').read_text(errors='replace')
    assert 'PASS MiSTer shared text/graphics' in log,log[-3000:]
    latch=re.search(r'^PASS scan_config latched fields equal the written registers \((\d+) configurations, (\d+) text, (\d+) graphics, 0 wrong\)',log,re.M)
    window=re.search(r'^PASS scan_config window, border and raster position follow the engine \((\d+) pixel enables, 0 wrong\)',log,re.M)
    assert latch and window,log[-3000:]
    results=dict(configurations=int(latch.group(1)),text=int(latch.group(2)),graphics=int(latch.group(3)),pixel_enables=int(window.group(1)))
    (out/'result.json').write_bytes((json.dumps(dict(result='pass',scope='Simulation of the 256 KiB profile; no fit, timing or physical-board claim',
        provenance_sha256=sha(ROOT/'provenance.json'),bench_sha256=sha(bench),runner_sha256=sha(Path(__file__)),results=results,jobs=jobs),indent=2)+'\n').encode())
    print(f"PASS scan_config: {results['configurations']} configurations ({results['text']} text, {results['graphics']} graphics) match the written registers; window, border and raster position match the engine on {results['pixel_enables']} pixel enables")
if __name__=='__main__':main()
