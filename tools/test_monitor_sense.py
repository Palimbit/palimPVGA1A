# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Test the optional monitor overlay, including an unloaded-profile negative control."""
import argparse, hashlib, json, os, subprocess
from pathlib import Path
from check_profile import ROOT, verify

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--iverilog', required=True, type=Path)
    p.add_argument('--vvp', required=True, type=Path)
    p.add_argument('--ivl-base', type=Path)
    p.add_argument('--verilator', required=True, type=Path)
    p.add_argument('--verilator-root', required=True, type=Path)
    p.add_argument('--output', required=True, type=Path)
    a = p.parse_args()
    baseline = verify()
    overlay = json.loads((ROOT/'monitor-overlay.json').read_text())
    sha = lambda f: hashlib.sha256(f.read_bytes()).hexdigest()
    for name, digest in overlay['files_sha256'].items():
        assert sha(ROOT/name) == digest, name
    out = a.output.resolve()
    out.mkdir(parents=True, exist_ok=False)
    compiler = [str(a.iverilog.resolve())]
    if a.ivl_base:
        compiler += ['-B', str(a.ivl_base.resolve())]
    jobs = []
    env = dict(os.environ, VERILATOR_ROOT=a.verilator_root.resolve().as_posix())
    def run(name, command, negative=False):
        r = subprocess.run(list(map(str, command)), capture_output=True, text=True, timeout=120, env=env)
        log = r.stdout + r.stderr
        (out/(name+'.log')).write_text(log)
        if negative:
            assert r.returncode != 0 and 'sense RGB=' in log, log
        else:
            assert r.returncode == 0, log
        jobs.append(dict(name=name, exit_code=r.returncode, negative=negative,
                         log_sha256=sha(out/(name+'.log'))))
        return log
    for name, load in [('rgb', 7), ('unloaded-negative', 0)]:
        binary = out/(name+'.vvp')
        run(name+'-compile', compiler+['-g2012', '-s', 'monitor_sense_tb',
            '-Pmonitor_sense_tb.COLOR_LOAD='+str(load), '-o', binary,
            ROOT/'rtl/monitor/palim_pvga1a_monitor_sense.v', ROOT/'tests/monitor_sense_tb.sv'])
        log = run(name, [a.vvp.resolve(), binary], negative=(load == 0))
        if load == 7:
            assert 'PASS monitor load profiles 12 vectors' in log, log
    for name, manifest, wrapper in [
        ('profile256', baseline, 'rtl/monitor/palim_pvga1a_video.v'),
        ('scalable', json.loads((ROOT/'profiles.json').read_text()),
         'rtl/monitor/palim_pvga1a_video_scalable.v')]:
        entries = manifest['sources']
        sources = [ROOT/(e['path'] if isinstance(e, dict) else e) for e in entries]
        sources = [s for s in sources if s.name != 'palim_pvga1a_video.v']
        sources += [ROOT/wrapper, ROOT/'rtl/monitor/palim_pvga1a_monitor_sense.v']
        run(name+'-elaboration', [a.verilator.resolve(), '--lint-only', '--timing',
            '-Wno-fatal', '--top-module', 'palim_pvga1a_video',
            '--Mdir', out/(name+'-lint'), *sources])
    result = dict(status='pass', rgb_vectors=12, negative_controls_rejected=1,
                  wrapper_elaborations=2, jobs=jobs,
                  files_sha256=overlay['files_sha256'],
                  limits=['Nominal functional thresholds, not analogue measurements',
                          'No new physical acceptance or full-game RTL execution'])
    (out/'report.json').write_text(json.dumps(result, indent=2)+'\n')
    print('PASS monitor RGB/monochrome/unloaded vectors, negative control and both wrappers')

if __name__ == '__main__':
    main()
