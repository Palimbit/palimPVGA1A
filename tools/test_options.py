# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Qualify the selectable options of the 256 KiB profile and guard its defaults.

Jobs (all are simulation only; no fit, timing or physical-board claim):

  baseline   Lockstep: the default build against the sources of the commit
             named in provenance.json:rebaseline. Both designs receive the
             stimulus of the authored regression; every output is compared on
             every clock. Needs that commit in the local Git history. The
             reference keeps the module names of its commit; its top is read
             from that commit's provenance.json.
  rename     Lockstep against the sources of the commit before the rename
             (provenance.json:rename), with every option enabled on both
             designs. Together with baseline, which runs the defaults, this
             checks that the rename changed no output. Needs that commit.
  neutral    Lockstep: the default build against the build with the options
             that must not change any output (see NEUTRAL below).
  compact    Lockstep: the default build against COMPACT_HOST=1, twice: with
             the defaults, and with the external dot enable, the register
             status and the neutral options on both designs.
             The copy of the fixture holds its reset for 140 clocks, because
             COMPACT_HOST=1 takes no request in the 128 clocks that follow the
             start of a reset; the substitution is recorded in the result.
  control    Negative control of the comparison: the default build against
             REGISTERED_POSITION=1, which moves the text coordinates by one
             pixel enable. The run must stop on a lockstep mismatch.
  registers  Host-register check of the chip-behaviour options, run with the
             defaults and with every option enabled.
  options    The authored regression on the build with every option enabled.
  late-memory  The authored regression with a memory that answers each display
             request 3 to 14 clocks after it, a different number each time,
             with the defaults and with COMPACT_DISPLAY=1. A copy of the top
             with the response strobe of COMPACT_DISPLAY tied to the request
             handshake must fail there.
  reference  Lockstep against an external copy of the 48 profile256 sources
             (--reference-dir), with --param NAME=VALUE applied to this
             repository's build. Used to compare a consumer's private copy.
             Unconnected ports of the reference are not promoted to errors,
             because an older wrapper may not connect ports it does not use.

The references of baseline and rename are older than the datasheet corrections
of 2026-11-21 (docs/datasheet-corrections-20261121.md) and still halve the dot
clock in text when PR2 bit 0 is 0. For those two jobs the copy of the fixture
writes PR2 bit 0 = 1 in text profiles 11 and 12, the only two that clear it, so
that the comparison covers everything the corrections did not change; the
substitution is recorded in the result. The corrected behaviour itself is
checked by tools/test_datasheet_corrections.py, and the other jobs run the
fixture as it is. rsp_unclaimed did not exist in those commits and is not
compared. The reference job does not make the substitution: a copy older than
the corrections is expected to differ in text profiles 11 and 12.

Since 2026-12-25 every AC13 value is accepted (docs/panning-values-20261225.md).
Those references refuse the values that the data sheet does not list, such as
the 8 of nine-dot text while eight dots are being set up, and so take the new
display format some clocks later. For the same two jobs the copy of the fixture
therefore writes AC13 = 0 before each change of format; this is recorded too.
tools/test_panning_values.py checks the values themselves.

Since 2026-11-28 the RGB outputs hold for the whole pixel period
(docs/pixel-hold-20261128.md); the earlier sources change them on the edges
between two pixel enables. baseline and rename therefore compare red, green
and blue only at pixel_ce_out, and the reference job does so with
--rgb-at-enable. tools/test_pixel_hold.py checks the hold itself.
"""
import argparse,hashlib,json,os,re,subprocess,time
from pathlib import Path
from check_profile import PYTHON3,ROOT,verify

# Options that select an implementation and must leave every output unchanged.
NEUTRAL=dict(SHARED_RASTER=1,SPLIT_ROW_CACHE=1,WINDOW_RAM_DELAY=1)
# Every option at its non-default setting; the dot clock is the 28.32 MHz pair.
ALL=dict(NEUTRAL,PR1_ADDRESSING_ONLY=1,PR0_SEVEN_BIT_OFFSET=1,LOCKED_PR_READABLE=1,RESET_PR5_STATUS=4,TEXT_MDA=1,
         REGISTERED_POSITION=1,PRIME_BOTH_ROW_BANKS=1,ROW_CACHE_RAM_STYLE='"M9K, no_rw_check"',
         DOT_CLOCK_NUMERATOR=5035,DOT_CLOCK_DENOMINATOR=5664)
# The options job also builds with the external dot enable (tests/palim_pvga1a_video_tb.sv
# drives dot_ce at the rates of the internal tick) and with STATUS_FROM_REGISTERS. The
# lockstep jobs keep ALL: their references predate both options.
OPTIONS_JOB=dict(ALL,EXTERNAL_DOT_ENABLE=1,STATUS_FROM_REGISTERS=1)
REGISTER_OPTIONS=dict(PR1_ADDRESSING_ONLY=1,PR0_SEVEN_BIT_OFFSET=1,LOCKED_PR_READABLE=1,RESET_PR5_STATUS=10)
OUTPUTS=[('req_ready',1),('rsp_valid',1),('rsp_error',1),('rsp_data',8),('backend_valid',1),('backend_write',1),
         ('backend_addr',16),('backend_wdata',32),('backend_mask',4),('video_valid',1),('video_reserved',1),('video_addr',16),
         ('raster_x',12),('raster_y',11),('raster_visible',1),('configured',1),('fault',1),('hsync',1),('vsync',1),
         ('pixel_ce_out',1),('raster_border',1),('red',5),('blue',5),('green',6)]
# rsp_unclaimed exists since 2026-11-21, vclk_select, pclk_divided, crt_irq and scan_config since 2026-11-28, ds16_n and sfdbk_n since 2026-12-24;
# they are compared when the reference is the current source.
CURRENT_OUTPUTS=OUTPUTS+[('rsp_unclaimed',1),('vclk_select',2),('pclk_divided',1),('crt_irq',1),('ds16_n',1),('sfdbk_n',1),('scan_config',80)]
INPUTS=['clk','reset_n','bridge_idle','req_valid','req_io','req_write','req_addr','req_data','backend_ready','backend_rsp',
        'backend_error','backend_rdata','video_ready','video_rsp','video_data']
DUT='palim_pvga1a_video dut(.*);'
# The PR2 value of the text profiles in the fixture, and the same line with bit 0 kept at 1.
PR2_STIMULUS="pair(20'h3ce,12,profile==2?33:profile==4?9:profile==5?25:(profile==11 || profile==12)?0:1);"
PR2_BIT0_SET="pair(20'h3ce,12,profile==2?33:profile==4?9:profile==5?25:1);"
# The start of a change of display format in the fixture, and the same line with AC13 = 0 first.
FORMAT_STIMULUS="  bus(1,0,20'h3da,0,0,0);bus(1,1,20'h3c0,0,0,0);\n"
FORMAT_AC13_ZERO="  bus(1,0,20'h3da,0,0,0);ac(19,0);bus(1,1,20'h3c0,0,0,0);\n"

# The reset of the fixture, and one that lasts 140 clocks: COMPACT_HOST=1 takes no
# request in the 128 clocks that follow the start of a reset.
RESET_STIMULUS="repeat(3)@(negedge clk);reset_n=1;"
LONG_RESET="repeat(140)@(negedge clk);reset_n=1;"

# The memory model of the fixture answers a display request after a fixed time;
# the late-memory job makes the time vary.
MEMORY_DELAY='saved_addr<=video_addr;delay_cycles<=3;reads++;'
LATE_MEMORY='saved_addr<=video_addr;delay_cycles<=2+$urandom_range(11);reads++;'
STROBE='.video_ready(video_ready),.video_rsp(video_rsp),.video_data(video_data),\n   .port_idle'
STROBE_MUTANT='.video_ready(video_ready),.video_rsp(video_valid && video_ready),.video_data(video_data),\n   .port_idle'

def prefixed(sources):
    """Return {name: text} with every module defined in the set renamed ref_<module>."""
    texts={name:data.decode('utf-8').replace('\r\n','\n') for name,data in sources.items()}
    modules=set()
    for text in texts.values():modules.update(re.findall(r'^\s*(?:\(\*[^\n]*?\*\)\s*)?module\s+(\w+)',text,re.M))
    pattern=re.compile(r'\b('+'|'.join(sorted(modules,key=len,reverse=True))+r')\b')
    return {'ref_'+name:pattern.sub(r'ref_\1',text) for name,text in texts.items()},modules

def instance(parameters):
    if not parameters:return DUT
    return 'palim_pvga1a_video #('+','.join(f'.{k}({v})' for k,v in parameters.items())+') dut(.*);'

def fixture(parameters,lockstep,reference_top=None,reference_parameters=None,older_reference=False,OUTPUTS=OUTPUTS,rgb_at_enable=False,long_reset=False):
    """Parameterize a COPY of the authored fixture; the tracked file is not changed."""
    s=(ROOT/'tests/palim_pvga1a_video_tb.sv').read_text()
    assert s.count(DUT)==1 and s.count(PR2_STIMULUS)==1
    if older_reference:
        assert s.count(FORMAT_STIMULUS)==2
        s=s.replace(PR2_STIMULUS,PR2_BIT0_SET).replace(FORMAT_STIMULUS,FORMAT_AC13_ZERO)
    if long_reset:
        assert s.count(RESET_STIMULUS)==1;s=s.replace(RESET_STIMULUS,LONG_RESET)
    extra=''
    if lockstep:
        width=sum(w for _,w in OUTPUTS)
        extra='\n'+''.join(f' wire [{w-1}:0] ref_{n};\n' for n,w in OUTPUTS)
        generics='#('+','.join(f'.{k}({v})' for k,v in reference_parameters.items())+') ' if reference_parameters else ''
        # The current source also takes dot_ce (EXTERNAL_DOT_ENABLE) and monitor_detect
        # (MONITOR_DETECT_INPUT), both since 2026-11-28.
        inputs=INPUTS+(['dot_ce','monitor_detect'] if ('vclk_select',2) in OUTPUTS else [])
        extra+=f' ref_{reference_top} {generics}reference('+','.join([f'.{n}({n})' for n in inputs]+[f'.{n}(ref_{n})' for n,_ in OUTPUTS])+');\n'
        # rgb_at_enable: red, green and blue are compared only at pixel_ce_out,
        # for references older than the pixel-period hold of 2026-11-28.
        def term(n,r):return f'({r}pixel_ce_out?{r}{n}:0)' if rgb_at_enable and n in ('red','green','blue') else r+n
        extra+=f' wire [{width-1}:0] lock_dut={{'+','.join(term(n,'') for n,_ in OUTPUTS)+'};\n'
        extra+=f' wire [{width-1}:0] lock_ref={{'+','.join(term(n,'ref_') for n,_ in OUTPUTS)+'};\n'
        extra+=(' longint lock_cycles=0;\n always @(posedge clk)begin\n  lock_cycles++;\n'
                '  if(lock_dut!==lock_ref)$fatal(1,"lockstep mismatch at cycle %0d: differing output bits %h",lock_cycles,lock_dut^lock_ref);\n'
                ' end\n final $display("PASS lockstep cycles=%0d outputs=%0d bits",lock_cycles,'+str(width)+');\n')
    s=s.replace(DUT,instance(parameters)+extra)
    if parameters.get('SHARED_RASTER'):
        # The fixture observes the raster counters; with one raster they live in the top.
        assert '_engine.timing.' in s
        s=s.replace('dut.text_engine.timing.','dut.shared.raster.timing.').replace('dut.graphics_engine.timing.','dut.shared.raster.timing.')
    return s

def main():
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--verilator',required=True,type=Path);p.add_argument('--make',required=True,type=Path)
    p.add_argument('--verilator-root',required=True,type=Path);p.add_argument('--output',required=True,type=Path)
    p.add_argument('--jobs',nargs='+',choices=['baseline','rename','neutral','compact','control','registers','options','late-memory','reference'],default=['baseline','rename','neutral','compact','control','registers','options','late-memory'])
    p.add_argument('--rgb-at-enable',action='store_true',help='reference job: compare red, green and blue only at pixel_ce_out')
    p.add_argument('--reference-dir',type=Path);p.add_argument('--param',action='append',default=[],metavar='NAME=VALUE')
    a=p.parse_args();m=verify();out=a.output.resolve()
    assert out.is_relative_to((ROOT/'build').resolve()) and not out.exists();out.mkdir(parents=True)
    sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
    env=dict(os.environ);env['VERILATOR_ROOT']=a.verilator_root.resolve().as_posix()
    env['PATH']=str(a.make.resolve().parent)+os.pathsep+env['PATH']
    if os.name=='nt':env['PATH']='C:/msys64/usr/bin;'+env['PATH']
    sources=[ROOT/e['path'] for e in m['sources']]
    memory=ROOT/'tests/palim_pvga1a_video_memory.sv'
    inputs=sources+[ROOT/'tests/palim_pvga1a_video_tb.sv',memory,ROOT/'tests/option_registers_tb.sv',Path(__file__)]
    before={str(f.relative_to(ROOT)):sha(f) for f in inputs}
    jobs=[];results={}
    def run(folder,name,command,expect_failure=None):
        start=time.time()
        with (folder/name).open('wb') as log:
            r=subprocess.run(list(map(str,command)),cwd=folder,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=3000)
        jobs.append(dict(log=str((folder/name).relative_to(out)),exit_code=r.returncode,seconds=round(time.time()-start,3),sha256=sha(folder/name)))
        if expect_failure:
            assert r.returncode and expect_failure in (folder/name).read_text(errors='replace'),f'{folder.name}: expected "{expect_failure}"'
        elif r.returncode:raise RuntimeError((folder/name).read_text(errors='replace')[-4500:])
        print('PASS',folder.name,name,flush=True)
    def simulate(folder,top,files,generics=(),strict_pins=True,expect_failure=None):
        run(folder,'verilate.log',[a.verilator,'--cc','-fno-inline-cfuncs','--exe','--main','--timing','--assert','-Wno-fatal',*generics,
            *(['-Werror-PINMISSING'] if strict_pins else []),'-Werror-UNDRIVEN','-Werror-MULTIDRIVEN','-Werror-LATCH',
            '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0','--top-module',top,'--Mdir','obj',*files])
        run(folder,'build.log',[a.make,'-C','obj','-f',f'V{top}.mk','-j4',PYTHON3])
        run(folder,'simulation.log',[folder/'obj'/(f'V{top}'+('.exe' if os.name=='nt' else ''))],expect_failure)
        for f in (folder/'obj').iterdir():
            if f.is_file() and f.suffix in ('.gch','.o','.a','.d'):f.unlink()
        return (folder/'simulation.log').read_text()
    def regression(log):
        """The pass conditions of tools/test_profile.py, unchanged."""
        assert 'PASS MiSTer shared text/graphics' in log
        for mode in range(4):
            assert f'PASS graphics frame mode{mode} ' in log
            assert f'PASS CPU VRAM readback during graphics mode{mode}' in log
        for profile in range(13):assert f'PASS text frame profile{profile} ' in log
        assert 'PASS graphics vertical-clock/row-repeat separation' in log
        pixels=sum(map(int,re.findall(r'PASS graphics frame mode\d samples=(\d+)',log)))
        assert len(re.findall(r'PASS graphics frame mode\d samples=',log))==12 and pixels==2384000
        assert 'PASS VRAM error propagation' in log
        return dict(text_profiles=13,graphics_frames=12,graphics_pixels=pixels)
    def lockstep(name,reference,parameters,strict_pins=True,expect_mismatch=False,top=m['profile']['top'],reference_parameters=None,older_reference=False,outputs=OUTPUTS,rgb_at_enable=False,long_reset=False):
        folder=out/name;folder.mkdir()
        files,modules=prefixed(reference);assert top in modules
        ref=[]
        for file_name,text in files.items():(folder/file_name).write_bytes(text.encode());ref.append(folder/file_name)
        (folder/'lockstep_tb.sv').write_bytes(fixture(parameters,True,top,reference_parameters,older_reference,outputs,rgb_at_enable,long_reset).encode())
        log=simulate(folder,'palim_pvga1a_video_tb',[*sources,*ref,folder/'lockstep_tb.sv',memory],['-GNATIVE_MEMORY=1'],strict_pins,
                     'lockstep mismatch at cycle' if expect_mismatch else None)
        if expect_mismatch:
            results[name]=dict(parameters=parameters,mismatch_detected=True,first_mismatch_cycle=int(re.search(r'lockstep mismatch at cycle (\d+)',log).group(1)))
            return
        cycles=re.search(r'PASS lockstep cycles=(\d+)',log);assert cycles,log[-2000:]
        results[name]=dict(regression(log),parameters=parameters,compared_clock_cycles=int(cycles.group(1)),
                           compared_output_bits=sum(w for _,w in outputs),mismatches=0)
    for job in a.jobs:
        if job in ('baseline','rename'):
            commit=m['rebaseline' if job=='baseline' else 'rename']['previous_commit']
            show=lambda path:subprocess.run(['git','-C',str(ROOT),'show',f'{commit}:{path}'],capture_output=True,check=True).stdout
            old=json.loads(show('provenance.json'))
            both=dict(ALL) if job=='rename' else {}
            lockstep(job,{Path(e['path']).name:show(e['path']) for e in old['sources']},both,top=old['profile']['top'],reference_parameters=both,older_reference=True,rgb_at_enable=True)
            results[job]['reference_commit']=commit;results[job]['fixture_substitution']='PR2 bit 0 written as 1 in text profiles 11 and 12; AC13 written as 0 before each change of format';results[job]['reference_top']=old['profile']['top']
            results[job]['rgb_compared']='at pixel_ce_out only: the reference predates the pixel-period hold of 2026-11-28'
            if both:results[job]['parameters']={k:str(v) for k,v in both.items()};results[job]['reference_parameters']='the same'
        elif job=='neutral':
            lockstep('neutral',{f.name:f.read_bytes() for f in sources},dict(NEUTRAL),outputs=CURRENT_OUTPUTS)
        elif job=='compact':
            # COMPACT_HOST=1 against the default, with the defaults and with the external dot enable, the register
            # status and the neutral options on both sides.
            current={f.name:f.read_bytes() for f in sources}
            lockstep('compact',current,dict(COMPACT_HOST=1),outputs=CURRENT_OUTPUTS,long_reset=True)
            both=dict(NEUTRAL,EXTERNAL_DOT_ENABLE=1,STATUS_FROM_REGISTERS=1)
            lockstep('compact-external',current,dict(both,COMPACT_HOST=1),reference_parameters=both,outputs=CURRENT_OUTPUTS,long_reset=True)
            for name in ('compact','compact-external'):results[name]['fixture_substitution']='the first reset lasts 140 clocks'
        elif job=='control':
            lockstep('control',{f.name:f.read_bytes() for f in sources},dict(REGISTERED_POSITION=1),expect_mismatch=True,outputs=CURRENT_OUTPUTS)
        elif job=='reference':
            assert a.reference_dir,'--reference-dir is required'
            names=[Path(e['path']).name for e in m['sources'] if 'stage_path' in e]
            reference={n:(a.reference_dir/n).read_bytes() for n in names}
            parameters=dict(item.split('=',1) for item in a.param)
            lockstep('reference',reference,parameters,strict_pins=False,rgb_at_enable=a.rgb_at_enable)
            if a.rgb_at_enable:results['reference']['rgb_compared']='at pixel_ce_out only'
            results['reference']['reference_sha256']={n:hashlib.sha256(b).hexdigest() for n,b in reference.items()}
        elif job=='registers':
            results['registers']={}
            for label,parameters in (('default',{}),('enabled',REGISTER_OPTIONS)):
                folder=out/f'registers-{label}';folder.mkdir()
                log=simulate(folder,'option_registers_tb',[*sources,ROOT/'tests/option_registers_tb.sv'],[f'-G{k}={v}' for k,v in parameters.items()])
                for key in ('locked extension registers','PR1 organizations','PR0 offsets','memory claim','option registers'):assert f'PASS {key}' in log,log[-2000:]
                results['registers'][label]=dict(parameters=parameters,transactions=int(re.search(r'transactions=(\d+)',log).group(1)))
        elif job=='options':
            folder=out/'options';folder.mkdir()
            (folder/'options_tb.sv').write_bytes(fixture(dict(OPTIONS_JOB),False).encode())
            log=simulate(folder,'palim_pvga1a_video_tb',[*sources,folder/'options_tb.sv',memory],['-GNATIVE_MEMORY=1'])
            results['options']=dict(regression(log),parameters={k:str(v) for k,v in OPTIONS_JOB.items()})
        elif job=='late-memory':
            text=fixture({},False);assert text.count(MEMORY_DELAY)==1
            late=text.replace(MEMORY_DELAY,LATE_MEMORY);top=ROOT/'rtl/profile256/palim_pvga1a_video.v'
            for name,parameters,mutant in (('late-memory',{},False),('late-memory-compact',dict(COMPACT_DISPLAY=1),False),('late-memory-mutant',dict(COMPACT_DISPLAY=1),True)):
                folder=out/name;folder.mkdir();files=list(sources)
                if mutant:
                    code=top.read_text();assert code.count(STROBE)==1
                    (folder/top.name).write_bytes(code.replace(STROBE,STROBE_MUTANT).encode());files[files.index(top)]=folder/top.name
                (folder/'late_tb.sv').write_bytes(late.replace(DUT,instance(parameters)).encode())
                run(folder,'verilate.log',[a.verilator,'--cc','--exe','--main','--timing','--assert','-Wno-fatal','-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0',
                    '--top-module','palim_pvga1a_video_tb','--Mdir','obj',*files,folder/'late_tb.sv',memory])
                run(folder,'build.log',[a.make,'-C','obj','-f','Vpalim_pvga1a_video_tb.mk','-j4',PYTHON3])
                run(folder,'simulation.log',[folder/'obj'/('Vpalim_pvga1a_video_tb'+('.exe' if os.name=='nt' else ''))],'%Fatal' if mutant else None)
                for f in (folder/'obj').iterdir():
                    if f.is_file() and f.suffix in ('.gch','.o','.a','.d'):f.unlink()
                log=(folder/'simulation.log').read_text(errors='replace')
                results[name]=dict(rejected=True,by=re.search(r'%Fatal.*',log).group(0).split(': ',1)[-1]) if mutant else dict(regression(log),parameters={k:str(v) for k,v in parameters.items()})
    assert all(sha(ROOT/n)==h for n,h in before.items()),'Input changed during the run'
    result=dict(result='pass',scope='Simulation of the 256 KiB profile options; no fit, timing or physical-board claim',
        provenance_sha256=sha(ROOT/'provenance.json'),inputs=before,results=results,jobs=jobs)
    (out/'result.json').write_bytes((json.dumps(result,indent=2)+'\n').encode());print('PASS option qualification:',', '.join(results))
if __name__=='__main__':main()
