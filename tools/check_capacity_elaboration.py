# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Verify that invalid capacity/port-width contracts fail elaboration."""
import argparse,hashlib,json,os,subprocess
from pathlib import Path
from check_profile import ROOT,verify

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--verilator',required=True,type=Path);p.add_argument('--verilator-root',required=True,type=Path);p.add_argument('--output',required=True,type=Path)
 a=p.parse_args();verify();m=json.loads((ROOT/'profiles.json').read_text());out=a.output.resolve()
 assert out.is_relative_to((ROOT/'build').resolve()) and not out.exists();out.mkdir(parents=True)
 env=dict(os.environ);env['VERILATOR_ROOT']=a.verilator_root.resolve().as_posix()
 if os.name=='nt':env['PATH']='C:/msys64/ucrt64/bin;C:/msys64/usr/bin;'+env['PATH']
 sources=[ROOT/n for n in m['sources']];sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
 hashes={str(f.relative_to(ROOT)):sha(f) for f in sources};results=[]
 for top in ['palim_pvga1a_video','palim_pvga1a_vram_bram']:
  for size,width,valid in [(262144,16,True),(524288,17,True),(1048576,18,True),(393216,16,False),(1048576,16,False),(262144,18,False)]:
   log=out/f'{top}-{size}-{width}.log'
   cmd=[str(a.verilator.resolve()),'--lint-only','--timing','-Wno-fatal','--top-module',top,f'-GMEMORY_BYTES={size}',f'-GADDR_BITS={width}',*map(str,sources)]
   with log.open('wb') as f:r=subprocess.run(cmd,cwd=out,env=env,stdout=f,stderr=subprocess.STDOUT,timeout=120)
   text=log.read_text(errors='replace')
   assert (r.returncode==0)==valid,(top,size,width,text[-2000:])
   if not valid:assert 'PVGA_UNSUPPORTED_MEMORY_PROFILE' in text
   assert '%Warning-SELRANGE' not in text,(top,size,width,'out-of-range address slice')
   results.append(dict(top=top,memory_bytes=size,address_bits=width,expected_valid=valid,exit_code=r.returncode,log_sha256=sha(log)))
 assert all(sha(ROOT/n)==h for n,h in hashes.items())
 (out/'result.json').write_bytes((json.dumps(dict(result='pass',sources=hashes,cases=results,runner_sha256=sha(Path(__file__))),indent=2)+'\n').encode())
 print('PASS: six valid elaborations and six rejected invalid capacity/width configurations')
if __name__=='__main__':main()
