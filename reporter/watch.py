#!/usr/bin/env python3
"""The coordinator's rounds: is every agent, machine and service all right, and does anything need the owner?

Writes Live/health.json, which colours the sphere at the centre of the Map, and prints only
what changed since the last round, so a scheduler can deliver the output as it is. The first
round after 9:00 also prints a short morning summary.

  watch.py           one round
  watch.py --dry     print everything found; write nothing

Reads task front matter and the live reports. Never reads chats, and skips the Personal department.
Standard library only; runs on the MacBook.
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import time
import urllib.parse
import urllib.request
from datetime import date, datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from live import DOCS, SYNCTHING, front_matter, nudge_file, org_rows, owner_name, private  # noqa: E402

STATE = Path(__file__).resolve().parent / 'watch.json'
MACHINES = {'mac': 'MacBook', 'omen': 'Omen'}
QUIET = 200          # seconds before a machine's report counts as missing
SOON = 3             # days
STALE = 3            # days a task may sit in "doing" without an update
MORNING = 9
# The coordinator speaks for its own departments only. Every other agent raises its own tasks.
# BUILDEROS_DEPARTMENTS=engineering,operations; empty means every department.
MINE = set(filter(None, os.environ.get('BUILDEROS_DEPARTMENTS', '').split(',')))
# Optional checks: the ssh host that runs the server, and a LaunchAgent that runs every night.
SERVER = os.environ.get('BUILDEROS_SERVER_HOST')
NIGHTLY = os.environ.get('BUILDEROS_NIGHTLY')


def issue(key: str, level: str, text: str, agent: str | None = None) -> dict:
    """level: 'problem' = something is broken, 'attention' = the owner should look."""
    return {'key': key, 'level': level, 'text': text, 'agent': agent}


# ---------- checks ----------

def check_live(docs: Path, now: float) -> list[dict]:
    found, seen, hidden = [], {}, private(docs)
    for m, name in MACHINES.items():
        if not any(name in where for _, _, where in org_rows(docs)):
            continue        # nobody works on a machine like that here
        try:
            d = json.loads((docs / 'Live' / f'{m}.json').read_text(encoding='utf-8'))
            if now - d['at'] <= QUIET:
                seen[m] = {s['agent'] for s in d['sessions'] if s.get('agent')}
                continue
            found.append(issue(f'machine:{m}', 'problem', f'The {name} stopped reporting {ago(now - d["at"])} ago'))
        except (OSError, ValueError, KeyError, TypeError):
            found.append(issue(f'machine:{m}', 'problem', f'The {name} has no live report'))
    for agent, name, where in dict.fromkeys(org_rows(docs)):
        for m in seen:      # a silent machine is one problem, not one per agent
            if agent not in hidden and MACHINES[m] in where and agent not in seen[m]:
                found.append(issue(f'agent:{agent}:{m}', 'attention', f"{name} isn't standing by on the {MACHINES[m]}", agent))
    return found


def check_tasks(docs: Path, today: date) -> list[dict]:
    found = []
    for path in sorted((docs / 'Tasks').glob('t-*.md')):
        try:
            t = front_matter(path)
            if t.get('status') == 'done' or t.get('department') == 'personal' or (MINE and t.get('department') not in MINE):
                continue
            title, owner = t.get('title', path.stem), t.get('owner') or None
            who = owner if owner != owner_name(docs).lower().replace(' ', '-') else None
            if t.get('status') == 'blocked':
                found.append(issue(f'blocked:{path.stem}', 'attention', f'Blocked: {title}', who))
            if t.get('due'):
                days = (date.fromisoformat(t['due']) - today).days
                if days < 0:
                    found.append(issue(f'late:{path.stem}', 'attention', f'Overdue: {title}', who))
                elif days <= SOON:
                    when = 'today' if days == 0 else 'tomorrow' if days == 1 else f'in {days} days'
                    # The key has no day count, so a deadline is announced once, not daily.
                    found.append(issue(f'due:{path.stem}', 'attention', f'Due {when}: {title}', who))
            if t.get('status') == 'doing' and t.get('updated'):
                idle = (today - date.fromisoformat(t['updated'][:10])).days
                if idle >= STALE:
                    found.append(issue(f'stale:{path.stem}', 'attention', f'No update for {idle} days: {title}', who))
        except (OSError, ValueError):
            continue        # half-synced or hand-broken; the next round sees it
    return found


def check_server() -> list[dict]:
    if not SERVER:
        return []
    cmd = ['/usr/bin/ssh', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=10', SERVER,
           'docker ps --format "{{.Names}} {{.Status}}"']
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
    except subprocess.TimeoutExpired:
        r = None
    if r is None or r.returncode:
        return [issue('mini', 'problem', "The server machine can't be reached")]
    up = dict(line.split(' ', 1) for line in r.stdout.splitlines() if ' ' in line)
    return [issue(f'server:{c}', 'problem', f'{label} is down')
            for c, label in (('builderos', 'The BuilderOS server'), ('builderos-syncthing', 'File sync'))
            if not up.get(c, '').startswith('Up') or 'unhealthy' in up[c]]


def check_sync() -> list[dict]:
    try:
        key = re.search(r'<apikey>([^<]+)', SYNCTHING.read_text(encoding='utf-8')).group(1)
        q = urllib.parse.urlencode({'folder': 'hermes-docs'})
        req = urllib.request.Request(f'http://127.0.0.1:8384/rest/db/status?{q}', headers={'X-API-Key': key})
        with urllib.request.urlopen(req, timeout=10) as r:
            s = json.load(r)
    except (OSError, ValueError, AttributeError):
        return [issue('sync', 'problem', "File sync isn't running on the MacBook")]
    if s.get('state') == 'error' or s.get('errors'):
        return [issue('sync', 'problem', 'File sync has errors on the MacBook')]
    return []


def check_nightly() -> list[dict]:
    if not NIGHTLY:
        return []
    label = f'gui/{os.getuid()}/{NIGHTLY}'
    r = subprocess.run(['/bin/launchctl', 'print', label], capture_output=True, text=True)
    if r.returncode:
        return [issue('nightly', 'attention', 'The nightly job is switched off')]
    m = re.search(r'last exit code = (\d+)', r.stdout)
    return [issue('nightly', 'problem', 'The nightly job failed')] if m and m.group(1) != '0' else []


# ---------- reporting ----------

def ago(seconds: float) -> str:
    m = int(seconds // 60)
    return f'{m} min' if m < 120 else f'{m // 60} hours' if m < 2880 else f'{m // 1440} days'


def level(issues: list[dict]) -> str:
    levels = {i['level'] for i in issues}
    return 'problem' if 'problem' in levels else 'attention' if levels else 'ok'


def message(issues: list[dict], before: dict[str, str], morning: bool) -> str:
    """What to tell the owner: news since the last round, or everything in the morning. Empty = say nothing."""
    now = {i['key']: i['text'] for i in issues}
    if morning:
        if not issues:
            return f'Good morning, {owner_name(DOCS)}. Every agent and service is fine, and nothing needs you.'
        ranked = sorted(issues, key=lambda i: i['level'] != 'problem')
        return f'Good morning, {owner_name(DOCS)}. This needs you:\n' + '\n'.join(f'- {i["text"]}' for i in ranked)
    lines = [f'- {t}' for k, t in now.items() if k not in before]
    # Finished tasks clear themselves quietly; only repaired things are worth a word.
    lines += [f'- Fixed: {t}' for k, t in before.items()
              if k not in now and k.split(':')[0] in ('machine', 'agent', 'mini', 'server', 'sync', 'nightly')]
    return '\n'.join(lines)


def confirmed(issues: list[dict], pending: list[str], before: dict[str, str]) -> list[dict]:
    """Hold back a machine or service fault until a second round sees it: laptops sleep and links blip."""
    steady = ('blocked', 'late', 'due', 'stale', 'nightly')
    return [i for i in issues if i['key'].split(':')[0] in steady or i['key'] in pending or i['key'] in before]


def main() -> None:
    now = time.time()
    found = check_live(DOCS, now) + check_tasks(DOCS, date.today()) + check_server() + check_sync() + check_nightly()
    if '--dry' in sys.argv:
        print(json.dumps({'level': level(found), 'issues': found}, indent=1, ensure_ascii=False))
        return
    try:
        old = json.loads(STATE.read_text())
    except (OSError, ValueError):
        old = {}
    before = old.get('told', {})
    issues = confirmed(found, old.get('pending', []), before)
    today = date.today().isoformat()
    morning = datetime.now().hour >= MORNING and old.get('morning') != today
    text = message(issues, before, morning)

    health = DOCS / 'Live' / 'health.json'
    tmp = health.with_name('.health.json.tmp')
    tmp.write_text(json.dumps({'at': int(now), 'level': level(issues), 'issues': issues}, indent=1, ensure_ascii=False), encoding='utf-8')
    os.replace(tmp, health)
    nudge_file('Live/health.json')
    STATE.parent.mkdir(parents=True, exist_ok=True)
    STATE.write_text(json.dumps({'told': {i['key']: i['text'] for i in issues}, 'pending': [i['key'] for i in found],
                                 'morning': today if morning else old.get('morning')}))
    if text:
        print(text)


if __name__ == '__main__':
    main()
