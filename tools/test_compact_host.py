# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Qualify COMPACT_HOST (2026-12-22).

tests/compact_host_tb.sv runs the top with COMPACT_HOST=1 beside the top with
COMPACT_HOST=0 on the same random requests and compares every output, the
configuration sequencer and its "format changed" conditions on every clock.

  seeds     the bench on the current sources, once per seed: must pass;
  mutants   the bench on copies of the sources with one change each in the
            COMPACT_HOST logic (see MUTANTS): each must stop on a mismatch.

Icarus Verilog. Simulation only; no fit, timing or physical-board claim. The
lockstep of the authored regression is the job compact of tools/test_options.py."""
import argparse,hashlib,json,shutil,subprocess,time
from pathlib import Path
from check_profile import ROOT,verify

C='rtl/profile256/palim_pvga1a_color_host.v';T='rtl/profile256/palim_pvga1a_video.v';D='rtl/profile256/palim_pvga1a_ramdac.v'
# name, file, text, replacement
MUTANTS=[
    ('crtc_mask',C,"writable=crtc_allowed;","writable=8'hff;"),
    ('crtc_last',C,"stored=crtc_index<=24;","stored=crtc_index<=23;"),
    ('pal_pas',C,"if(pr4[2] || video_enabled)stored=0;","if(pr4[2])stored=0;"),
    ('pal_lock',C,"if(pr4[2] || video_enabled)stored=0;","if(video_enabled)stored=0;"),
    ('ac_mode',C,"0:writable=8'hef;","0:writable=8'hff;"),
    ('ac_overscan_lock',C,"1:begin writable=8'hff;if(pr4[2])stored=0;end","1:begin writable=8'hff;end"),
    ('ac_planes',C,"2:writable=8'h3f;","2:writable=8'hff;"),
    ('ac_pan',C,"3,4:writable=8'h0f;","3,4:writable=8'h1f;"),
    ('ac_phase',C,"stored=ac_write_port && ac_data_phase;","stored=ac_write_port;"),
    ('ac_ega',C,"wire ac_write_port=req_addr==20'h003c0 || pr4[1] && req_addr==20'h003c1;","wire ac_write_port=req_addr==20'h003c0;"),
    ('seq0',C,"case(seq_index)0:writable=8'h03;","case(seq_index)0:writable=8'h07;"),
    ('seq1',C,"1:writable=8'h3d;","1:writable=8'h3f;"),
    ('seq2',C,"2:writable=8'h0f;3:writable=8'h3f;","2:writable=8'h1f;3:writable=8'h3f;"),
    ('seq3',C,"3:writable=8'h3f;default","3:writable=8'h7f;default"),
    ('seq4',C,"default:writable=8'h0e;endcase","default:writable=8'h0f;endcase"),
    ('seq_last',C,"stored=seq_index<=4;","stored=seq_index<=3;"),
    ('gc_nibble',C,"0,1,2,6,7:writable=8'h0f;","0,1,2,6,7:writable=8'h1f;"),
    ('gc3',C,"3:writable=8'h1f;","3:writable=8'h3f;"),
    ('gc4',C,"4:writable=8'h03;","4:writable=8'h07;"),
    ('gc5',C,"5:writable=8'h7b;","5:writable=8'h7f;"),
    ('pr0',C,"9,10:writable=8'h7f;","9,10:writable=8'hff;"),
    ('unlock',C,"stored=gc_index<=8 || gc_index!=15 && unlocked;","stored=gc_index!=15;"),
    ('pr5',C,"readable=gc_index!=15;","readable=1;"),
    ('misc_lock',C,"writable={~pr3[7:6],6'b101111};","writable=8'hef;"),
    ('merge',C,"wire [7:0] merged=(shadow_q & ~pending_mask) | (pending_data & pending_mask);","wire [7:0] merged=pending_data;"),
    ('f_crt8',C,"7'h08:format_bits=8'h9f;","7'h08:format_bits=8'hff;"),
    ('f_cursor',C,"7'h0a,7'h0b,","7'h0b,"),
    ('f_start',C,"7'h0c,7'h0d,","7'h0c,"),
    ('f_crtc',C,"7'b00?????:format_bits=8'hff;","7'b00?????:format_bits=8'hfe;"),
    ('f_gc5',C,"7'h45:format_bits=8'h70;","7'h45:format_bits=8'h78;"),
    ('f_pr2',C,"7'h4c:format_bits=8'hff;","7'h4c:format_bits=8'h7f;"),
    ('f_pr3',C,"7'h4d:format_bits=8'he7;","7'h4d:format_bits=8'hff;"),
    ('f_pr4',C,"7'h4e:format_bits=8'h03;","7'h4e:format_bits=8'h07;"),
    ('f_clocking',C,"7'h51:format_bits=8'h1f;","7'h51:format_bits=8'h3f;"),
    ('f_map',C,"7'h53:format_bits=8'hff;","7'h53:format_bits=8'h00;"),
    ('f_misc',C,"7'h58:format_bits=8'hff;","7'h58:format_bits=8'h7f;"),
    ('dac_port',C,"assign shadow_use=!(accept && !local_select && dac_select);","assign shadow_use=1;"),
    ('clear_half',C,"if(clearing==7'h7f)cleared<=1;","if(clearing==7'h3f)cleared<=1;"),
    ('no_clear',C,"if(!reset_n && reset_seen)begin clearing<=0;cleared<=0;end","if(0)begin clearing<=0;cleared<=0;end"),
    ('write_answer',C,"answer<=io && !req_write && readable;","answer<=io && readable;"),
    ('derived',T,"assign config_moved=host_config_change || derived!={sparse_display,text_ok,graphics_ok};","assign config_moved=host_config_change;"),
    ('since_start',T,"if(state==WAIT_CONFIG)moved_since_start<=0;else if(config_moved)moved_since_start<=1;","if(state==WAIT_CONFIG)moved_since_start<=0;"),
    ('start_priority',T,"if(state==WAIT_CONFIG)moved_since_start<=0;else if(config_moved)moved_since_start<=1;","if(config_moved)moved_since_start<=1;else if(state==WAIT_CONFIG)moved_since_start<=0;"),
    ('shadow_half',D,".cpu_address(shadow_use?{1'b1,shadow_address}:{1'b0,ram_address}),",".cpu_address(shadow_use?{1'b0,shadow_address}:{1'b0,ram_address}),"),
]

def main():
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--iverilog',required=True,type=Path);p.add_argument('--vvp',required=True,type=Path)
    p.add_argument('--output',required=True,type=Path);p.add_argument('--seeds',nargs='+',type=int,default=[1,7,23])
    p.add_argument('--rounds',type=int,default=6);p.add_argument('--mutants',action='store_true')
    p.add_argument('--mutant-seeds',nargs='+',type=int,default=[1,7]);p.add_argument('--mutant-rounds',type=int,default=3)
    a=p.parse_args();m=verify();out=a.output.resolve()
    assert out.is_relative_to((ROOT/'build').resolve()) and not out.exists();out.mkdir(parents=True)
    sources=[e['path'] for e in m['sources']];bench='tests/compact_host_tb.sv'
    def run(root,name,seed,rounds):
        image=out/(name+'.vvp');start=time.time()
        r=subprocess.run([str(a.iverilog.resolve()),'-g2012','-o',str(image),'-s','compact_host_tb',*[str(root/f) for f in sources],str(root/bench)],
                         capture_output=True,text=True,timeout=600)
        assert r.returncode==0,(name,(r.stdout+r.stderr)[-2000:])
        r=subprocess.run([str(a.vvp.resolve()),'-n',str(image),f'+seed={seed}',f'+rounds={rounds}'],capture_output=True,text=True,timeout=3000)
        image.unlink();text=r.stdout+r.stderr
        line=[x for x in text.splitlines() if 'PASS compact host' in x or 'mismatch' in x or 'FATAL' in x]
        return dict(seed=seed,rounds=rounds,passed='PASS compact host' in text,mismatch='mismatch at cycle' in text,
                    line=(line[0] if line else text[-300:]).replace(str(out).replace('\\','/'),'').strip(),seconds=round(time.time()-start,1))
    result=dict(result='pass',scope='Simulation only (Icarus Verilog); no fit, timing or physical-board claim',
                inputs={f:hashlib.sha256((ROOT/f).read_bytes()).hexdigest() for f in sources+[bench]},seeds=[],mutants={})
    for seed in a.seeds:
        r=run(ROOT,f'seed{seed}',seed,a.rounds);result['seeds'].append(r);print('seed',seed,r['line'],flush=True)
        assert r['passed'],r
    if a.mutants:
        for name,path,old,new in MUTANTS:
            root=out/('mutant-'+name);shutil.copytree(ROOT/'rtl',root/'rtl');shutil.copytree(ROOT/'tests',root/'tests')
            text=(root/path).read_bytes().decode();assert text.count(old)==1,name
            (root/path).write_bytes(text.replace(old,new).encode())
            for seed in a.mutant_seeds:
                r=run(root,'mutant-'+name+'-run',seed,a.mutant_rounds)
                if not r['passed']:break
            shutil.rmtree(root)
            result['mutants'][name]=dict(r,rejected=(not r['passed']) and r['mismatch'])
            print('mutant',name,'rejected' if result['mutants'][name]['rejected'] else 'SURVIVED',r['line'][-120:],flush=True)
        survivors=[n for n,r in result['mutants'].items() if not r['rejected']]
        result['mutants_rejected']=len(MUTANTS)-len(survivors);result['mutants_total']=len(MUTANTS)
        assert not survivors,survivors
    (out/'result.json').write_bytes((json.dumps(result,indent=2)+'\n').encode())
    print('PASS COMPACT_HOST:',len(a.seeds),'seeds'+(f", {len(MUTANTS)} mutants rejected" if a.mutants else ''))
if __name__=='__main__':main()
