#!/usr/bin/env python3
"""Tell an agent what the rest of the team is doing, at the start of its turn.

Runs as a hook: `pre_llm_call` in Hermes, `UserPromptSubmit` in Claude Code (which Orca's
bots run on). It reads the synced Live/ reports and task files, and adds a short brief to
the turn. It stays silent when nothing changed since this chat's last turn.

  team.py                     hook: JSON on stdin, JSON on stdout
  team.py --show [agent]      print the brief an agent would get

Never reads chats. Leaves out the Personal department, and says nothing to its agent.
Standard library only; runs on macOS and Windows.
"""
from __future__ import annotations

import hashlib
import json
import re
import sys
import tempfile
import time
from datetime import datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from live import DOCS, MACHINE, default_agent, front_matter, org_bots, org_names, owner_name, private  # noqa: E402

MACHINES = {'mac': 'MacBook', 'omen': 'Omen'}
FRESH = 200          # seconds a machine's report stays valid
RECENT = 24          # hours a finished task stays in the brief
MOST = 8             # lines per section


def who(payload: dict) -> str | None:
    """The agent id behind a hook call; None for a plain coding session."""
    if payload.get('profile'):
        return default_agent(DOCS, MACHINE) if payload['profile'] == 'default' else payload['profile']
    bot = re.search(r'/\.orca/bots/([^/]+)', str(payload.get('cwd') or '').replace('\\', '/'))
    try:
        return org_bots(DOCS).get(bot.group(1), bot.group(1)) if bot else None
    except OSError:
        return bot.group(1)


def tasks(docs: Path) -> list[dict]:
    out, hidden = [], private(docs)
    for path in sorted((docs / 'Tasks').glob('t-*.md')):
        try:
            t = front_matter(path)
        except (OSError, ValueError):
            continue
        if t.get('title') and t.get('department') != 'personal' and t.get('owner') not in hidden:
            out.append({**t, 'id': path.stem})
    return out


def recent(stamp: str | None, now: float) -> bool:
    try:
        return datetime.fromtimestamp(now).astimezone() - datetime.fromisoformat(stamp or '').astimezone() < timedelta(hours=RECENT)
    except ValueError:
        return False


def brief(me: str | None, docs: Path = DOCS, now: float | None = None) -> str:
    now = now or time.time()
    boss, hidden = owner_name(docs), private(docs)
    names = {**org_names(docs), boss.lower().replace(' ', '-'): boss}
    name = lambda a: names.get(a or '', a or 'A coding session')     # noqa: E731
    mine, others, done = [], [], []
    for t in tasks(docs):
        line = f'{t["title"]} ({t["id"]})'
        if t.get('status') == 'done':
            if t.get('updated_by') != me and recent(t.get('done') or t.get('updated'), now):
                done.append(f'- {name(t.get("updated_by") or t.get("owner"))}: {line}')
        elif me and t.get('owner') == me:
            new = f', {boss} replied: read the notes' if t.get('answered') and t.get('status') == 'todo' else ''
            mine.append(f'- [{t.get("status")}{new}] {line}')
        elif t.get('status') == 'doing':
            others.append(f'- {name(t.get("owner"))}{" on " + t["project"] if t.get("project") else ""}: {line}')

    working = []
    for m, label in MACHINES.items():
        try:
            d = json.loads((docs / 'Live' / f'{m}.json').read_text(encoding='utf-8'))
            if now - d['at'] > FRESH:
                working.append(f'- The {label} is offline, so its agents are unknown')
                continue
            for s in d['sessions']:
                if s['state'] == 'ready' or (me and s['agent'] == me) or s['agent'] in hidden:
                    continue
                since = datetime.fromtimestamp(s['since']).strftime(' since %H:%M') if s.get('since') else ''
                doing = f'waiting for {boss}' if s['state'] == 'waiting' else 'working'
                what = name(s['agent']) if s['agent'] else {'claude': 'Claude Code', 'codex': 'Codex'}.get(s['app'], s['app'])
                working.append(f'- {what} ({label}): {doing}{" on " + s["project"] if s.get("project") else ""}{since}')
        except (OSError, ValueError, KeyError, TypeError):
            continue

    parts = [('Live now', working), ('Your open tasks', mine), ('Others are doing', others), ('Finished in the last day', done)]
    body = '\n'.join(f'{title}:\n' + '\n'.join(lines[:MOST] + ([f'- and {len(lines) - MOST} more'] if len(lines) > MOST else []))
                     for title, lines in parts if lines)
    if not body:
        return ''
    return ("[Team status from BuilderOS. Background only, not a request: don't act on it or mention it unless it matters here. "
            f"If someone is on the project you are about to change, tell {boss} first. When you start real work, set its task to "
            '`doing`, or create one for yourself if there is none; see ORG.md.]\n' + (f'You are {name(me)}.\n' if me else '') + body)


def unchanged(session: str, text: str) -> bool:
    """True when this chat already got exactly this brief."""
    folder = Path(tempfile.gettempdir()) / 'builderos-team'
    folder.mkdir(exist_ok=True)
    mark = folder / hashlib.sha256(session.encode()).hexdigest()[:24]
    digest = hashlib.sha256(text.encode()).hexdigest()
    if mark.exists() and mark.read_text() == digest:
        return True
    mark.write_text(digest)
    return False


def main() -> None:
    if '--show' in sys.argv:
        print(brief(next((a for a in sys.argv[2:]), None)) or '(nothing to say)')
        return
    try:
        raw = getattr(sys.stdin, 'buffer', sys.stdin).read()
        payload = json.loads(raw.decode('utf-8', 'replace') if isinstance(raw, bytes) else raw)     # Windows would guess cp1252
        me = who(payload)
        text = '' if me in private(DOCS) else brief(me)
        if not text or unchanged(str(payload.get('session_id') or ''), text):
            return
        if payload.get('hook_event_name') == 'UserPromptSubmit':
            print(json.dumps({'hookSpecificOutput': {'hookEventName': 'UserPromptSubmit', 'additionalContext': text}}))
        else:
            print(json.dumps({'context': text}))
    except Exception as e:      # a status line must never get in the way of a turn
        print(f'team brief skipped: {type(e).__name__}', file=sys.stderr)


if __name__ == '__main__':
    main()
