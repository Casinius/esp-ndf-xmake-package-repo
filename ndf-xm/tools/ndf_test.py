#!/usr/bin/env python3
"""Discover, flash, run and judge esp-ndf test applications (docs/TESTING.md).

  ndf_test.py list   [PATH...] [--kind unit|bench|manual|example|all]
  ndf_test.py run    [PATH...] [--kind unit] [--board devkit|box3] [--no-build] [--keep-going]
  ndf_test.py run    components/drivers/spi/test_apps/spi_unit        # one application
  ndf_test.py run    components/drivers                               # every test app below a folder

Applications come from apps.json (the xmake registry); a PATH argument selects every registry entry
below it, and "T=PATH" is accepted as well (that is how `xmake list T=...` passes the filter).
Each entry may carry a "test" block with the keys the old ndf-info target used to print:
  kind      unit (self-checking, run by default) | bench (prints numbers) | manual (scope / two boards / host script) | example
  board     devkit | box3 | any            board it needs (any = devkit)        (default devkit)
  pass      regex that ends the run and counts as a pass   (default: "=== unit: N/N passed ===" with N equal)
  timeout   seconds to wait for it                                              (default 60)
  host      host script to run after flashing (two-board / host-driven tests)
  note      wiring / setup the test needs
  allow     words that are expected in the console and must not fail the run (crash tests print PANIC)
  quiet     seconds to keep watching after the pass line: a second pass line (a reboot loop) fails the run
Only non-default keys are present in apps.json. A run fails when "pass" is not seen in time or the console
shows a line with FAIL / PANIC.
"""
import argparse, json, os, re, subprocess, sys, time

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
DEFAULT_PASS = r'=== unit: (\d+)/(\d+) passed ==='


def _json(name):
    try:
        with open(os.path.join(ROOT, name)) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def boards():
    """board name -> USB serial id (boards.json, the old board table)"""
    b = _json('boards.json')
    return {k.lower(): v for k, v in b.items() if isinstance(v, str)}


def registry():
    """every application in apps.json, sorted by path (the old discovery order)"""
    apps = _json('apps.json').get('apps', [])
    return sorted(apps, key=lambda a: a['path'])


def discover(paths):
    """registry paths selected by the PATH arguments (relative to the current directory like before)"""
    apps = registry()
    if not paths:
        return [a['path'] for a in apps]
    want = []
    for p in paths:
        if p.startswith('T='):                       # `xmake list T=examples/rf_lab`
            p = p[2:]
        p = os.path.abspath(p)
        rel = os.path.relpath(p, ROOT)
        want.append('' if rel == '.' else rel)
    out = []
    for a in apps:
        path = a['path']
        if any(w == '' or path == w or path.startswith(w + os.sep) for w in want):
            out.append(path)
    return out


def info(app):
    """the old ndf-info fields, from the registry entry and its defaults"""
    a = next((x for x in registry() if x['path'] == app), None)
    if a is None:
        return {}
    t = a.get('test') or {}
    return {
        'TEST_KIND': t.get('kind') or 'example',
        'TEST_BOARD': t.get('board') or 'devkit',
        'TEST_PASS': t.get('pass') or DEFAULT_PASS,
        'TEST_TIMEOUT': int(t.get('timeout') or 60),
        'TEST_HOST': t.get('host') or '',
        'TEST_NOTE': t.get('note') or '',
        'TEST_ALLOW': t.get('allow') or '',
        'TEST_QUIET': int(t.get('quiet') or 0),
    }


def port_ready(port, grace=20):
    """the port of a board that just reset on purpose comes back within a few seconds; a board that does not is left alone"""
    t = time.time()
    while not os.path.exists(port):
        if time.time() - t > grace: return False
        time.sleep(0.5)
    return True


def testlog(name, lines):
    os.makedirs(os.path.join(ROOT, 'build', 'testlogs'), exist_ok=True)
    with open(os.path.join(ROOT, 'build', 'testlogs', name.replace('/', '__') + '.log'), 'w') as f:
        f.write('\n'.join(lines) + '\n')


def build_flash(app, port):
    """build and flash one application with xmake; returns None or a message"""
    if not os.path.exists(os.path.join(ROOT, 'xmake.lua')):
        return 'no xmake.lua in %s: the xmake engine is not there' % ROOT
    env = dict(os.environ, PORT=port)
    try:
        r = subprocess.run(['xmake', 'flash'], cwd=os.path.join(ROOT, app), env=env,
                           capture_output=True, text=True, timeout=300)
    except subprocess.TimeoutExpired:
        return 'build/flash timed out after 300 s'
    except OSError as e:
        return 'xmake could not be started: %s' % e
    if r.returncode:
        return (r.stdout + r.stderr)[-600:]
    return None


def run_one(app, kv, port, build=True):
    name = app                                 # registry-relative path, as in apps.json
    if not port_ready(port):
        return 'NOPORT', f'{port} missing'
    if build:
        err = build_flash(name, port)
        if err:
            return 'BUILD', err
    if kv.get('TEST_HOST'):                                 # two-board / host-driven test: the script judges by its exit code
        b = boards()
        env = dict(os.environ, NDF_PORT=port, PEER_PORT=b.get('peer', b.get('box3', '')))
        try:
            r = subprocess.run([sys.executable, os.path.join(ROOT, kv['TEST_HOST'])], env=env, capture_output=True, text=True,
                               timeout=kv['TEST_TIMEOUT'])
            out = (r.stdout + r.stderr).strip().splitlines()
            rc = r.returncode
        except subprocess.TimeoutExpired as e:
            raw = e.stdout or ''
            if isinstance(raw, bytes):
                raw = raw.decode(errors='replace')
            out = [l for l in raw.splitlines() if l] + [f'no result in {kv["TEST_TIMEOUT"]} s']
            rc = 1
        except OSError as e:
            out, rc = ['host script could not be started: %s' % e], 1
        if rc:
            testlog(name, out)
        return ('PASS' if not rc else 'FAIL'), (out[-1] if out else '')
    pat = re.compile(kv['TEST_PASS'])
    p = subprocess.Popen([sys.executable, os.path.join(ROOT, 'tools', 'run_app.py'), port, '@@never@@', str(kv['TEST_TIMEOUT'])],
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    log, verdict = [], None
    allow = kv.get('TEST_ALLOW', '').split()
    t_pass = None
    for line in p.stdout:
        line = line.rstrip()
        log.append(line)
        bad = re.search(r'\bFAIL\b|PANIC', line)
        if bad and bad.group(0) not in allow:
            verdict = verdict or ('FAIL', line.strip())
        m = pat.search(line)
        if m:
            if t_pass is not None:                       # the pass line again during the quiet time: it rebooted
                verdict = ('FAIL', 'pass line seen twice (reboot loop?): ' + line.strip()); break
            ok = True
            if len(m.groups()) >= 2 and m.group(1).isdigit():         # "P/N passed": every test passed
                ok = m.group(1) == m.group(2)
            if not (verdict and verdict[0] == 'FAIL'):
                verdict = ('PASS', line.strip()) if ok else ('FAIL', line.strip())
            if not kv['TEST_QUIET']: break
            t_pass = time.time()
        if t_pass is not None and time.time() - t_pass > kv['TEST_QUIET']: break
    p.kill()
    if verdict is None:
        verdict = ('TIMEOUT', f'no "{kv["TEST_PASS"]}" in {kv["TEST_TIMEOUT"]} s')
    if verdict[0] != 'PASS':
        testlog(name, log)
    return verdict[0], verdict[1]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('cmd', choices=['list', 'run'])
    ap.add_argument('paths', nargs='*')
    ap.add_argument('--kind', default='unit')
    ap.add_argument('--board', default=None, help='run only tests that need this board')
    ap.add_argument('--no-build', action='store_true', help='do not build / flash, run what is on the board')
    ap.add_argument('--keep-going', action='store_true', default=True)
    a = ap.parse_args()
    b = boards()
    apps = discover(a.paths)
    rows = []
    for d in apps:
        kv = info(d)
        if not kv: continue
        if a.kind != 'all' and kv['TEST_KIND'] != a.kind: continue
        board = 'devkit' if kv['TEST_BOARD'] == 'any' else kv['TEST_BOARD']
        if a.board and board != a.board: continue
        rows.append((d, kv, board))
    if a.cmd == 'list':
        for d, kv, board in rows:
            print(f'{kv["TEST_KIND"]:8} {board:7} {d}' + (f'   # {kv["TEST_NOTE"]}' if kv['TEST_NOTE'] else ''))
        print(f'{len(rows)} applications')
        return 0
    res = []
    for d, kv, board in rows:
        print(f'--- {d} ({board})', flush=True)
        if board not in b:
            v, msg = 'NOPORT', f'no board {board!r} in boards.json'
        else:
            v, msg = run_one(d, kv, b[board], not a.no_build)
        print(f'    {v}: {msg}', flush=True)
        res.append((d, v, msg))
    bad = [r for r in res if r[1] != 'PASS']
    print(f'\n{len(res) - len(bad)}/{len(res)} passed')
    for n, v, m in bad:
        print(f'  {v:8} {n}: {m}')
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
