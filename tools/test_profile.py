# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Run the authored native-BRAM text/graphics regression, without firmware."""
import argparse,hashlib,json,os,re,subprocess,time
from pathlib import Path
from check_profile import PYTHON3,ROOT,verify
def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--verilator',required=True,type=Path);p.add_argument('--make',required=True,type=Path)
    p.add_argument('--verilator-root',required=True,type=Path);p.add_argument('--output',required=True,type=Path)
    a=p.parse_args();m=verify();out=a.output.resolve()
    assert out.is_relative_to((ROOT/'build').resolve()) and not out.exists();out.mkdir(parents=True)
    sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
    env=dict(os.environ);env['VERILATOR_ROOT']=a.verilator_root.resolve().as_posix()
    env['PATH']=str(a.make.resolve().parent)+os.pathsep+env['PATH']
    if os.name=='nt':env['PATH']='C:/msys64/usr/bin;'+env['PATH']
    sources=[ROOT/e['path'] for e in m['sources']+m['tests']]
    jobs=[]
    def run(name,command):
        start=time.time()
        with (out/name).open('wb') as log:
            r=subprocess.run(list(map(str,command)),cwd=out,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=1200)
        jobs.append(dict(log=name,exit_code=r.returncode,seconds=round(time.time()-start,3),sha256=sha(out/name)))
        if r.returncode:raise RuntimeError((out/name).read_text(errors='replace')[-4500:])
        print('PASS',name,flush=True)
    run('verilate.log',[a.verilator,'--cc','-fno-inline-cfuncs','--exe','--main','--timing','--assert','-Wno-fatal',
       '-GNATIVE_MEMORY=1','-Werror-PINMISSING','-Werror-UNDRIVEN','-Werror-MULTIDRIVEN','-Werror-LATCH',
       '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0','--top-module','palim_pvga1a_video_tb','--Mdir','obj',*sources])
    run('build.log',[a.make,'-C','obj','-f','Vpalim_pvga1a_video_tb.mk','-j4',PYTHON3])
    binary=out/'obj'/('Vpalim_pvga1a_video_tb.exe' if os.name=='nt' else 'Vpalim_pvga1a_video_tb')
    run('simulation.log',[binary])
    log=(out/'simulation.log').read_text()
    assert 'PASS MiSTer shared text/graphics' in log
    for mode in range(4):
        assert f'PASS graphics frame mode{mode} ' in log
        assert f'PASS CPU VRAM readback during graphics mode{mode}' in log
    for profile in range(13):assert f'PASS text frame profile{profile} ' in log
    assert 'PASS graphics vertical-clock/row-repeat separation' in log
    pixels=sum(map(int,re.findall(r'PASS graphics frame mode\d samples=(\d+)',log)))
    assert len(re.findall(r'PASS graphics frame mode\d samples=',log))==12 and pixels==2384000
    assert 'PASS VRAM error propagation' in log
    removed=0
    for f in (out/'obj').iterdir():
        if f.is_file() and f.suffix in ('.gch','.o','.a','.d'):removed+=f.stat().st_size;f.unlink()
    result=dict(result='pass',scope='Authored native-BRAM simulation; no physical-board or full-fit claim',
       extraction_manifest_sha256=sha(ROOT/'provenance.json'),sources={e['path']:sha(ROOT/e['path']) for e in m['sources']+m['tests']},
       runner_sha256=sha(Path(__file__)),jobs=jobs,graphics_pixels=pixels,text_profiles=13,native_memory=True,
       compiler_cache_bytes_removed=removed,executable_sha256=sha(binary))
    (out/'result.json').write_text(json.dumps(result,indent=2)+'\n');print('PASS PVGA1A 256 KiB native-BRAM regression')
if __name__=='__main__':main()
