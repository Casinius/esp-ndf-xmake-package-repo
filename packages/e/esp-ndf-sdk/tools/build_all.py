#!/usr/bin/env python3
"""Build every application in apps.json with xmake; print failures and warnings.

  build_all.py [PATH...]      # every registry entry, or only those below the given paths
"""
import json, os, shutil, subprocess, sys

root = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
project = os.path.join(root, 'xmake.lua')


def registry():
    try:
        with open(os.path.join(root, 'apps.json')) as f:
            apps = json.load(f).get('apps', [])
    except (OSError, ValueError) as e:
        print('cannot read apps.json: %s' % e)
        return []
    return sorted(apps, key=lambda a: a['path'])


def selected(apath, paths):
    if not paths:
        return True
    apath = apath.rstrip('/')
    for p in paths:
        p = os.path.abspath(p)
        rel = os.path.relpath(p, root)
        if rel == '.': return True
        if apath == rel or apath.startswith(rel + os.sep): return True
    return False


apps = [a for a in registry() if selected(a['path'], sys.argv[1:])]
if not shutil.which('xmake'):
    note = 'xmake is not on PATH'
elif not os.path.exists(project):
    note = 'no xmake.lua in %s: the xmake engine is not there' % root
else:
    note = None
bad = 0
for a in apps:
    if note:
        bad += 1
        print('FAIL', a['path']); print('   ' + note)
        continue
    target = a.get('target') or a['path'].replace('/', '_')
    try:
        r = subprocess.run(['xmake', 'b', '-j8', target], cwd=root, capture_output=True, text=True,
                           timeout=1800)
    except subprocess.TimeoutExpired:
        bad += 1
        print('FAIL', a['path']); print('   timed out after 1800 s')
        continue
    except OSError as e:
        bad += 1
        print('FAIL', a['path']); print('   xmake could not be started: %s' % e)
        continue
    out = r.stdout + r.stderr
    if r.returncode:
        bad += 1
        print('FAIL', a['path'])
        errs = [l for l in out.splitlines() if 'error' in l or 'overflow' in l][:3]
        print('   ' + '\n   '.join(errs or out.strip().splitlines()[-3:]))
    for l in out.splitlines():
        if 'warning:' in l: print('WARN', a['path'], l.strip()[:150]); break
print(f'{len(apps)} applications, {bad} failed')
sys.exit(1 if bad else 0)
