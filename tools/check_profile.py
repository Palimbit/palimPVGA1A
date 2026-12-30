# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Verify the recorded source baseline without executing HDL.

The 256 KiB profile was extracted byte for byte, re-baselined on 2026-11-20
with build options and renamed the same day. provenance.json holds the current
hash of every source and the hash of its extracted bytes; the two dated records
named there (re-baseline and rename) must link one to the other for every file,
under the names each record used. Later changes of logic are listed in
provenance.json:changes, oldest first; each names a dated record with the hash
of every changed file before and after, and the chain from the rename to the
current hash must be complete."""
import hashlib,json,sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
# For make: the Verilator makefile runs python3, and on Windows the one of MSYS
# cannot open the paths with a drive letter that the tools pass.
PYTHON3='PYTHON3='+Path(sys.executable).as_posix()
def verify(root=ROOT):
    m=json.loads((root/'provenance.json').read_text())
    assert m['profile']['vram_bytes']==262144
    entries=m['sources']+m['tests'];seen=set()
    for entry in entries:
        rel=Path(entry['path']);assert not rel.is_absolute() and '..' not in rel.parts
        assert entry['path'] not in seen;seen.add(entry['path'])
        assert hashlib.sha256((root/rel).read_bytes()).hexdigest()==entry['sha256'],entry['path']
    # A source added after the rename names the dated record that added it.
    added=[e for e in m['sources'] if 'added' in e]
    for e in added:assert e['path'] in json.loads((root/e['added']).read_text())['added_files'],e['path']
    entries=[e for e in entries if 'added' not in e]
    m['added_sources']=len(added)
    assert len(m['sources'])-len(added)==49 and len(m['tests'])==2
    extracted=[e for e in m['sources'] if 'stage_path' in e];assert len(extracted)==48
    assert all(e['extraction_sha256']!=e['sha256'] for e in extracted)
    # Rename record: every current path and hash is the "after" of exactly one entry.
    rename=json.loads((root/m['rename']['record']).read_text())
    assert rename['previous_commit']==m['rename']['previous_commit']
    renamed={f['after_path']:f for f in rename['files']};assert len(renamed)==len(rename['files'])
    # Later change records carry a file from its hash at the rename to the current one.
    at_rename={entry['path']:entry['sha256'] for entry in entries};changed=set()
    for change in reversed(m.get('changes',[])):
        later=json.loads((root/change['record']).read_text())
        assert later['previous_commit']==change['previous_commit'] and later['date']==change['date']
        for f in later['files']:
            assert f['before_sha256']!=f['after_sha256'],f['path']
            if f['path'] in at_rename:
                assert at_rename[f['path']]==f['after_sha256'],f['path']
                at_rename[f['path']]=f['before_sha256'];changed.add(f['path'])
    for entry in entries:assert renamed[entry['path']]['after_sha256']==at_rename[entry['path']],entry['path']
    m['changed_since_rename']=len(changed)
    # Re-baseline record, in the names of its date: a file whose bytes before the
    # rename were not the extracted bytes must be listed from one hash to the other.
    record=json.loads((root/m['rebaseline']['record']).read_text())
    rebased={f['path']:(f['previous_sha256'],f['sha256']) for f in record['files']}
    unchanged=0
    for e in extracted:
        old=renamed[e['path']]
        if old['before_sha256']==e['extraction_sha256']:
            assert old['before_path'] not in rebased,e['path'];unchanged+=1
        else:assert rebased.get(old['before_path'])==(e['extraction_sha256'],old['before_sha256']),e['path']
    m['unchanged_until_rename']=unchanged
    return m
if __name__=='__main__':
    m=verify();print(f"PASS: 49 RTL and 2 test files match the recorded baseline, and {m['added_sources']} later RTL files their records; {m['unchanged_until_rename']} of 48 extracted sources were unchanged from extraction until the rename of 2026-11-20; {m['changed_since_rename']} files changed by later dated records")
