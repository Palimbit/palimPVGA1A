# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""PR1_ADDRESSING_ONLY on the capacity sources (rtl/scalable).

tests/addressing_only_capacity_tb.sv is run four times on profiles.json:sources
with MEMORY_BYTES=1048576: with the option and a bench memory that connects 16,
17 or 18 plane address bits (256, 512 or 1024 KiB installed), and once without
the option as the control (the default build keeps refusing the B aperture
while PR1[7:6] is not 00). It also checks that the option is refused with a
smaller MEMORY_BYTES. Simulation only; no fit, timing or physical-board claim."""
import argparse,hashlib,json,os,subprocess
from pathlib import Path
from check_profile import PYTHON3,ROOT,verify

def main():
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--verilator',required=True,type=Path);p.add_argument('--make',required=True,type=Path)
    p.add_argument('--verilator-root',required=True,type=Path);p.add_argument('--output',required=True,type=Path)
    a=p.parse_args();verify();m=json.loads((ROOT/'profiles.json').read_text());out=a.output.resolve()
    assert out.is_relative_to((ROOT/'build').resolve()) and not out.exists();out.mkdir(parents=True)
    sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
    for d in m['derivatives']:assert sha(ROOT/d['path'])==d['sha256'],d['path']
    env=dict(os.environ);env['VERILATOR_ROOT']=a.verilator_root.resolve().as_posix()
    env['PATH']=str(a.make.resolve().parent)+os.pathsep+env['PATH']
    if os.name=='nt':env['PATH']='C:/msys64/ucrt64/bin;C:/msys64/usr/bin;'+env['PATH']
    sources=[ROOT/n for n in m['sources']];bench=ROOT/'tests/addressing_only_capacity_tb.sv';top='addressing_only_capacity_tb'
    hashes={str(f.relative_to(ROOT)):sha(f) for f in sources+[bench]};results=[]
    def run(folder,name,command,may_fail=False):
        with (folder/name).open('wb') as log:
            r=subprocess.run(list(map(str,command)),cwd=folder,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=1200)
        if r.returncode and not may_fail:raise RuntimeError((folder/name).read_text(errors='replace')[-4500:])
        return r.returncode
    for option,bits in ((1,16),(1,17),(1,18),(0,18)):
        folder=out/f'ao{option}-{bits}';folder.mkdir()
        run(folder,'verilate.log',[a.verilator,'--cc','-fno-inline-cfuncs','--exe','--main','--timing','--assert','-Wno-fatal',
            '-Werror-PINMISSING','-Werror-UNDRIVEN','-Werror-MULTIDRIVEN','-Werror-LATCH',f'-GAO={option}',f'-GINSTALLED_BITS={bits}',
            '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0','--top-module',top,'--Mdir','obj',*sources,bench])
        run(folder,'build.log',[a.make,'-C','obj','-f',f'V{top}.mk','-j4','VERILATOR_ROOT='+env['VERILATOR_ROOT'],PYTHON3])
        run(folder,'simulation.log',[folder/'obj'/(f'V{top}'+('.exe' if os.name=='nt' else ''))])
        log=(folder/'simulation.log').read_text(errors='replace')
        assert f'PASS addressing-only capacity AO={option} installed_bits={bits}:' in log and 'FAIL' not in log,log[-3000:]
        results.append(dict(option=option,installed_bits=bits,passed=log.count('\nPASS ')+log.startswith('PASS ')-1,log_sha256=sha(folder/'simulation.log')))
        for f in (folder/'obj').iterdir():
            if f.is_file() and f.suffix in ('.gch','.o','.a','.d'):f.unlink()
        print('PASS',folder.name,flush=True)
    folder=out/'refused';folder.mkdir()
    for size in (262144,524288):
        code=run(folder,f'lint-{size}.log',[a.verilator,'--lint-only','--timing','-Wno-fatal','--top-module','palim_pvga1a_video',
            f'-GMEMORY_BYTES={size}','-GPR1_ADDRESSING_ONLY=1',*sources],may_fail=True)
        assert code!=0 and 'PVGA_PR1_ADDRESSING_ONLY_REQUIRES_1024K_OR_PROFILE256' in (folder/f'lint-{size}.log').read_text(errors='replace')
    assert all(sha(ROOT/n)==h for n,h in hashes.items()),'Input changed during the run'
    (out/'result.json').write_bytes((json.dumps(dict(result='pass',scope='Simulation; no board fit or physical-board claim',
        inputs=hashes,runs=results,refused_memory_bytes=[262144,524288],runner_sha256=sha(Path(__file__))),indent=2)+'\n').encode())
    print('PASS addressing-only capacity: 3 installed sizes, control and 2 refused elaborations',flush=True)
if __name__=='__main__':main()
