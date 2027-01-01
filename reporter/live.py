#!/usr/bin/env python3
"""Report which agents are live on this machine, for the glowing links in BuilderOS.

Writes Live/<machine>.json in the workspace folder whenever something
changes, and once a minute as a sign of life. It records who is working, in which
project and since when. It never stores titles, messages or any other content.
It also sends edited tasks, goals and notes to the other machines right away.

  live.py            run until stopped
  live.py --once     print one report and exit

Standard library only; runs on macOS and Windows.
"""
from __future__ import annotations

import json
import os
import re
import sqlite3
import subprocess
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

WINDOWS = os.name == 'nt'
HOME = Path.home()


def workspace() -> Path:
    """BUILDEROS_ROOT, else the path install-mac.sh saved in workspace.txt, else ~/Documents/Hermes."""
    saved = Path(__file__).resolve().parent / 'workspace.txt'
    named = os.environ.get('BUILDEROS_ROOT') or (saved.read_text(encoding='utf-8').strip() if saved.exists() else '')
    return Path(named).expanduser() if named else HOME / 'Documents' / 'Hermes'


DOCS = workspace()
HERMES = Path(os.environ.get('LOCALAPPDATA', HOME)) / 'hermes' if WINDOWS else HOME / '.hermes'
SYNCTHING = (Path(os.environ.get('LOCALAPPDATA', HOME)) / 'Syncthing' if WINDOWS
             else HOME / 'Library' / 'Application Support' / 'Syncthing') / 'config.xml'
MACHINE = 'omen' if WINDOWS else 'mac'
EVERY = 4                   # seconds between looks
HEARTBEAT = 60              # seconds between writes when nothing changes
QUIET = 600                 # a Claude Code session silent for this long is not working


# ---------- projects ----------

def norm(path: str) -> str:
    path = os.path.expanduser(re.sub(r'^[\w.-]{2,}:(?=\w:|~|/)', '', path.strip().strip('`')))
    return path.replace('\\', '/').rstrip('/').lower()


def projects(docs: Path) -> list[tuple[str, str]]:
    """(folder, project id), deepest folder first."""
    out = []
    for note in (docs / 'Projects').glob('*.md'):
        m = re.search(r'^\*\*Path:\*\*\s*(\S.*)$', note.read_text(encoding='utf-8'), re.M)
        if m:
            out.append((norm(m.group(1)), note.stem))
    return sorted(out, key=lambda p: -len(p[0]))


def front_matter(path: Path) -> dict[str, str]:
    m = re.match(r'---\n(.*?)\n---', path.read_text(encoding='utf-8').replace('\r\n', '\n'), re.S)
    pairs = re.findall(r'^(\w+):[ \t]*(.*)$', m.group(1), re.M) if m else []
    return {k: re.sub(r'\s+#.*$', '', v).strip().strip('\'"') for k, v in pairs}


def org_rows(docs: Path) -> list[tuple[str, str, str]]:
    """(agent id, name, machines) for every row of the Departments table in ORG.md."""
    out = []
    for row in re.findall(r'^\| \*\*.+$', (docs / 'ORG.md').read_text(encoding='utf-8'), re.M):
        cells = [c.strip() for c in row.strip('|').split('|')]
        if len(cells) >= 3:
            name = re.sub(r'\s*\(.*?\)', '', cells[1]).strip()
            # The MacBook's default Hermes profile keeps the id `hermes` whatever it is called.
            main = '(default)' in cells[1] and 'MacBook' in cells[2]
            out.append(('hermes' if main else name.lower().replace(' ', '-'), name, cells[2]))
    return out


def private(docs: Path) -> set[str]:
    """Agents of the Personal department, which is never reported. Raises when ORG.md can't be read: better silent than wrong."""
    rows = re.findall(r'^\| \*\*.+$', (docs / 'ORG.md').read_text(encoding='utf-8'), re.M)
    return {agent for row, (agent, _, _) in zip(rows, org_rows(docs)) if row.lower().startswith('| **personal**')}


def owner_name(docs: Path) -> str:
    """The person all of this is for: the **Owner:** line in ORG.md."""
    try:
        m = re.search(r'^\*\*Owner:\*\*\s*(.+)$', (docs / 'ORG.md').read_text(encoding='utf-8'), re.M)
        return m.group(1).strip() if m else 'You'
    except OSError:
        return 'You'


def org_bots(docs: Path) -> dict[str, str]:
    """Orca bot folder -> agent id, from the Workspace column. Bots that ORG.md doesn't list are not reported."""
    rows = re.findall(r'^\| \*\*.+$', (docs / 'ORG.md').read_text(encoding='utf-8'), re.M)
    return {m.group(1): a for row, (a, _, _) in zip(rows, org_rows(docs)) if (m := re.search(r'\.orca/bots/([\w-]+)', row))}


def default_agent(docs: Path, machine: str) -> str:
    """Agent id of a machine's default Hermes profile. Each machine's default is its own agent."""
    try:
        for row in re.findall(r'^\| \*\*.+$', (docs / 'ORG.md').read_text(encoding='utf-8'), re.M):
            cells = [c.strip() for c in row.strip('|').split('|')]
            if len(cells) >= 3 and '(default)' in cells[1] and {'mac': 'MacBook', 'omen': 'Omen'}[machine] in cells[2]:
                return 'hermes' if 'MacBook' in cells[2] else re.sub(r'\s*\(.*?\)', '', cells[1]).strip().lower().replace(' ', '-')
    except OSError:
        pass
    return 'hermes'


def org_names(docs: Path) -> dict[str, str]:
    try:
        return {agent: name for agent, name, _ in org_rows(docs)}
    except OSError:
        return {}


def current_projects(docs: Path) -> dict[str, str]:
    """Agent -> project of its one task in progress. Chats rarely start in the project's folder."""
    found: dict[str, set[str]] = {}
    for path in (docs / 'Tasks').glob('t-*.md'):
        try:
            t = front_matter(path)
        except (OSError, ValueError):
            continue
        if t.get('status') == 'doing' and t.get('owner') and t.get('project') and t.get('department') != 'personal':
            found.setdefault(t['owner'], set()).add(t['project'])
    return {a: p.pop() for a, p in found.items() if len(p) == 1}


def project_of(cwd: str | None, known: list[tuple[str, str]]) -> str | None:
    if not cwd:
        return None
    paths = [norm(cwd)]
    try:    # a git worktree belongs to the repo it was made from
        m = re.match(r'gitdir:\s*(.+?)[/\\]\.git[/\\]worktrees', (Path(cwd) / '.git').read_text())
        if m:
            paths.append(norm(m.group(1)))
    except OSError:
        pass
    return next((pid for p in paths for folder, pid in known if p == folder or p.startswith(folder + '/')), None)


# ---------- sources ----------

def session(agent, project, working, permanent, app, since):
    return {'agent': agent, 'project': project, 'state': 'working' if working else 'ready',
            'permanent': permanent, 'app': app, 'since': int(since) if since else None}


def hermes(home: Path, known, now: float, hidden: set[str], default: str = 'hermes') -> list[dict]:
    """Agents with a running turn, and those whose permanent Bot Chat is being served."""
    served: set[str] = set()
    try:
        g = json.loads((home / 'gateway_state.json').read_text(encoding='utf-8'))
        if g.get('gateway_state') == 'running' and now - (home / 'gateway_state.json').stat().st_mtime < 600:
            served = set(g.get('served_profiles') or [])
    except (OSError, ValueError):
        pass
    out = []
    for profile, db in [('default', home / 'state.db'), *((p.parent.name, p) for p in sorted((home / 'profiles').glob('*/state.db')))]:
        if profile in hidden or not db.exists():
            continue
        agent = default if profile == 'default' else profile
        try:
            con = sqlite3.connect(f'{db.as_uri()}?mode=ro', uri=True, timeout=2)
            try:
                leases = con.execute(
                    "select s.cwd, coalesce(s.title = 'Bot Chat', 0), l.conversation_id, l.acquired_at from session_turn_leases l"
                    ' left join sessions s on s.id = l.conversation_id where l.expires_at > ?', (now,)).fetchall()
                has_chat = con.execute("select 1 from sessions where title = 'Bot Chat' limit 1").fetchone()
                turns = {c: con.execute("select max(timestamp) from messages where session_id = ? and role = 'user'", (c,)).fetchone()[0]
                         for _, _, c, _ in leases}
            finally:
                con.close()
        except sqlite3.Error:
            continue
        for cwd, permanent, chat, acquired in leases:
            out.append(session(agent, project_of(cwd, known), True, bool(permanent), 'hermes', turns[chat] or acquired))
        if has_chat and profile in served and not any(s['agent'] == agent and s['permanent'] for s in out):
            out.append(session(agent, None, False, True, 'hermes', None))
    return out


def claude(home: Path, known, now: float, bots: dict[str, str] | None = None) -> list[dict]:
    """Claude Code sessions in the middle of a turn. Orca bots are Claude Code in ~/.orca/bots/<id>."""
    out = []
    for log in (home / '.claude' / 'projects').glob('*/*.jsonl'):
        try:
            age = now - log.stat().st_mtime
            if age > QUIET:
                continue
            with log.open('rb') as f:
                f.seek(max(0, log.stat().st_size - 262_144))
                lines = f.read().decode('utf-8', 'replace').splitlines()
        except OSError:
            continue
        cwd = last = None
        for line in reversed(lines):
            try:
                r = json.loads(line)
            except ValueError:
                continue
            cwd = cwd or r.get('cwd')
            if last is None and r.get('type') in ('user', 'assistant') and not r.get('isSidechain'):
                last = r
            if cwd and last:
                break
        if not last or not cwd:
            continue
        ended = last['type'] == 'assistant' and (last.get('message') or {}).get('stop_reason') in ('end_turn', 'stop_sequence')
        if ended and age > 5:
            continue
        bot = re.search(r'/\.orca/bots/([^/]+)', cwd.replace('\\', '/'))
        name = (bot.group(1) if bots is None else bots.get(bot.group(1))) if bot else None
        out.append(session(name, project_of(cwd, known), True, bool(bot), 'orca' if bot else 'claude', None))
    return out


def codex(home: Path, known, now: float) -> list[dict]:
    """Codex sessions in the middle of a turn."""
    out = []
    for log in (home / '.codex' / 'sessions').glob('*/*/*/*.jsonl'):
        try:
            if now - log.stat().st_mtime > QUIET:
                continue
            with log.open('rb') as f:
                cwd = json.loads(f.readline())['payload'].get('cwd')
                f.seek(max(0, log.stat().st_size - 1_048_576))
                turns = re.findall(rb'"type":\s*"(task_started|task_complete|turn_aborted)"', f.read())
        except (OSError, ValueError, KeyError):
            continue
        if turns and turns[-1] == b'task_started':
            out.append(session(None, project_of(cwd, known), True, False, 'codex', None))
    return out


WAITING = {'waiting', 'blocked', 'needs_input', 'needs-input', 'permission', 'attention'}


def orca_states(answer: dict) -> dict[str, tuple[str, float | None]]:
    """Bot id -> (state, since), from `orca worktree ps --json`. Ignores prompts and replies."""
    out = {}
    for w in (answer.get('result') or {}).get('worktrees') or []:
        bot = re.search(r'/\.orca/bots/([^/]+)$', w.get('path') or '')
        for a in (w.get('agents') or []) if bot else []:
            state = 'working' if a.get('state') == 'working' else 'waiting' if a.get('state') in WAITING else 'ready'
            if state != 'ready' or bot.group(1) not in out:
                out[bot.group(1)] = (state, (a.get('stateStartedAt') or 0) / 1000 or None)
    return out


def orca(home: Path, busy: set[str], known_bots: dict[str, str]) -> list[dict]:
    bots = [p.parent.name for p in (home / '.orca' / 'bots').glob('*/bot.json')]
    if not bots or WINDOWS or subprocess.run(['/usr/bin/pgrep', '-x', 'Orca'], capture_output=True).returncode:
        return []
    try:
        r = subprocess.run(['/usr/local/bin/orca', 'worktree', 'ps', '--json'], capture_output=True, text=True, timeout=5)
        states = orca_states(json.loads(r.stdout))
    except (OSError, ValueError, subprocess.TimeoutExpired):
        states = {}
    out = []
    for b in sorted(bots):
        state, since = states.get(b, ('ready', None))
        agent = known_bots.get(b)
        if agent and agent not in busy:
            s = session(agent, None, state == 'working', True, 'orca', since if state != 'ready' else None)
            out.append({**s, 'state': state})
    return out


def report(now: float) -> list[dict]:
    known, bots = projects(DOCS), org_bots(DOCS)
    found = hermes(HERMES, known, now, private(DOCS), default_agent(DOCS, MACHINE)) + claude(HOME, known, now, bots) + codex(HOME, known, now)
    found += orca(HOME, {s['agent'] for s in found if s['agent']}, bots)
    current = current_projects(DOCS)
    for s in found:
        if s['state'] == 'working' and not s['project']:
            s['project'] = current.get(s['agent'])
    unique = {(s['agent'], s['project'], s['app'], s['state']): s for s in found if s['agent'] or s['project']}
    return sorted(unique.values(), key=lambda s: json.dumps(s, sort_keys=True))


# ---------- writing ----------

def nudge() -> None:
    nudge_file(f'Live/{MACHINE}.json')


def nudge_file(sub: str) -> None:
    """Ask Syncthing to send a file now instead of at its next scan."""
    try:
        key = re.search(r'<apikey>([^<]+)', SYNCTHING.read_text(encoding='utf-8')).group(1)
        q = urllib.parse.urlencode({'folder': 'hermes-docs', 'sub': sub})
        req = urllib.request.Request(f'http://127.0.0.1:8384/rest/db/scan?{q}', method='POST', headers={'X-API-Key': key})
        urllib.request.urlopen(req, timeout=5).close()
    except (OSError, AttributeError):
        pass


def write(sessions: list[dict], now: float) -> None:
    path = DOCS / 'Live' / f'{MACHINE}.json'
    path.parent.mkdir(exist_ok=True)
    tmp = path.with_name(f'.{path.name}.tmp')
    tmp.write_text(json.dumps({'machine': MACHINE, 'at': int(now), 'sessions': sessions}, indent=1), encoding='utf-8')
    os.replace(tmp, path)
    nudge()


def edited(docs: Path) -> dict[str, float]:
    """Modification time of everything people and agents edit by hand."""
    out = {}
    for path in [docs / 'ORG.md', docs / 'NOW.md', *(p for d in ('Tasks', 'Goals', 'Projects') for p in (docs / d).glob('*.md'))]:
        try:
            out[path.relative_to(docs).as_posix()] = path.stat().st_mtime
        except OSError:
            pass
    return out


def main() -> None:
    if '--once' in sys.argv:
        print(json.dumps(report(time.time()), indent=1))
        return
    last, written, files = None, 0.0, edited(DOCS)
    while True:
        now = time.time()
        try:
            found = report(now)
            if found != last or now - written >= HEARTBEAT:
                write(found, now)
                last, written = found, now
            before, files = files, edited(DOCS)
            for name in {n.rsplit('/', 1)[0] if '/' in n else n for n, t in {**before, **files}.items() if before.get(n) != files.get(n)}:
                nudge_file(name)        # the changed folder, so a deleted file counts too
        except Exception as e:      # keep going: one bad read must not stop the lights
            print(f'{time.strftime("%F %T")} {type(e).__name__}: {e}', file=sys.stderr, flush=True)
        time.sleep(EVERY)


if __name__ == '__main__':
    main()
