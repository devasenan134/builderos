"""File store for HQ. The Markdown files in the synced Hermes folder are the database.

- ORG.md                 departments and agents (Departments table)
- Projects/<slug>.md     project notes (Path, Status, Next step, Department, auto facts)
- Goals/<id>.md          goals: YAML front matter + notes
- Tasks/<id>.md          tasks: YAML front matter + notes
- Live/<machine>.json    who is working right now, written by reporter/live.py
- Activity/commits.json  commits per project and day, written by commits.py on the MacBook

Agents read and edit the same files, so nothing here is the only copy of anything.
"""
from __future__ import annotations

import json
import os
import re
import secrets
import time
from dataclasses import dataclass
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

import yaml

TASK_STATUSES = ('todo', 'doing', 'blocked', 'done')
GOAL_STATUSES = ('active', 'done', 'dropped')
SOON = 3   # days before a due date that it starts to need the owner
LIVE_FOR = 200   # seconds a machine's report stays valid
HEALTH_FOR = 2700   # the coordinator's rounds are 15 minutes apart; allow two misses
ID_RE = re.compile(r'^[tg]-\d{8}-[0-9a-f]{4}$')
FM_RE = re.compile(r'\A---\n(.*?)\n---\n?(.*)\Z', re.S)


class NotFound(Exception):
    pass


class Invalid(Exception):
    pass


def slug(text: str) -> str:
    return re.sub(r'[^a-z0-9]+', '-', text.lower()).strip('-')


def now_iso() -> str:
    return datetime.now(timezone.utc).astimezone().isoformat(timespec='seconds')


def read_doc(path: Path) -> tuple[dict, str]:
    text = path.read_text(encoding='utf-8').replace('\r\n', '\n')
    m = FM_RE.match(text)
    if not m:
        return {}, text
    meta = yaml.safe_load(m.group(1)) or {}
    return (meta if isinstance(meta, dict) else {}), m.group(2)


def write_doc(path: Path, meta: dict, body: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = '---\n' + yaml.safe_dump(meta, sort_keys=False, allow_unicode=True) + '---\n' + body.rstrip() + '\n'
    tmp = path.with_name(f'.{path.name}.tmp')   # *.tmp is in the Syncthing ignore list
    tmp.write_text(text, encoding='utf-8')
    os.replace(tmp, path)


def _cell(s: str) -> str:
    return re.sub(r'[*`]', '', s).strip()


def _table(text: str, heading: str) -> list[list[str]]:
    """Rows of the first Markdown table under `## heading`."""
    m = re.search(rf'^## {re.escape(heading)}\s*$(.*?)(?=^## |\Z)', text, re.M | re.S)
    if not m:
        return []
    rows = [l for l in m.group(1).splitlines() if l.strip().startswith('|')]
    out = []
    for line in rows[2:]:   # skip header and --- row
        out.append([c.strip() for c in line.strip().strip('|').split('|')])
    return out


@dataclass
class Store:
    root: Path

    # ---------- live ----------

    def live(self, now: float | None = None) -> dict:
        """Who is working or standing by. Each machine reports once a minute; one that goes quiet is dropped."""
        now = time.time() if now is None else now
        sessions, machines = [], []
        for path in sorted((self.root / 'Live').glob('*.json')):
            if path.name == 'health.json':
                continue
            try:
                d = json.loads(path.read_text(encoding='utf-8'))
                if now - d['at'] > LIVE_FOR:
                    continue
                machines.append(d['machine'])
                sessions += [{**s, 'machine': d['machine']} for s in d['sessions']]
            except (OSError, ValueError, KeyError, TypeError):
                continue
        return {'sessions': sessions, 'machines': machines, 'health': self._health(now)}

    def _health(self, now: float) -> dict | None:
        """The coordinator's last round (reporter/watch.py); None when it is missing or too old to trust."""
        try:
            d = json.loads((self.root / 'Live' / 'health.json').read_text(encoding='utf-8'))
            if now - d['at'] > HEALTH_FOR or d['level'] not in ('ok', 'attention', 'problem'):
                return None
            return {'at': d['at'], 'level': d['level'], 'issues': d['issues']}
        except (OSError, ValueError, KeyError, TypeError):
            return None

    # ---------- org ----------
    def org(self) -> dict:
        path = self.root / 'ORG.md'
        if not path.exists():
            return {'departments': [], 'agents': [], 'coordinator': None, 'owner': {'id': 'you', 'name': 'You'}}
        text = path.read_text(encoding='utf-8')
        departments: dict[str, dict] = {}
        agents: dict[str, dict] = {}
        for row in _table(text, 'Departments'):
            if len(row) < 5:
                continue
            dept, agent, machine, owns, workspace = (_cell(c) for c in row[:5])
            did = slug(dept)
            d = departments.setdefault(did, {'id': did, 'name': dept, 'agents': [], 'owns': []})
            name = re.sub(r'\s*\((default|Orca)\)', '', agent).strip()
            # The MacBook's default profile can be renamed; its id can't. The Omen's default is an agent of its own.
            aid = 'hermes' if '(default)' in agent and 'MacBook' in machine else slug(name)
            platform = 'orca' if '(Orca)' in agent else 'hermes'
            a = agents.setdefault(aid, {'id': aid, 'name': name, 'platform': platform, 'machines': machine,
                                        'departments': [], 'owns': [], 'workspace': workspace})
            if did not in a['departments']:
                a['departments'].append(did)
            a['owns'].append(owns)
            if aid not in d['agents']:
                d['agents'].append(aid)
            d['owns'].append(owns)
        m = re.search(r'^\*\*Owner:\*\*\s*(.+)$', text, re.M)
        boss = _cell(m.group(1)) if m else 'You'      # the person all of this is for
        m = re.search(r'^\*\*Coordinator:\*\*\s*(.+)$', text, re.M)
        named = slug(_cell(m.group(1))) if m else None
        lead = next((a['id'] for a in agents.values() if named in (a['id'], slug(a['name']))), None)
        return {'departments': list(departments.values()), 'agents': list(agents.values()),
                'coordinator': lead, 'owner': {'id': slug(boss) or 'you', 'name': boss}}

    # ---------- projects ----------
    def projects(self) -> list[dict]:
        out = []
        for note in sorted((self.root / 'Projects').glob('*.md')):
            if note.name == 'PROJECTS.md':
                continue
            text = note.read_text(encoding='utf-8')

            def field(name):
                m = re.search(rf'^\*\*{name}:\*\*\s*(.+)$', text, re.M)
                return m.group(1).strip() if m else ''
            title = re.search(r'^# (.+)$', text, re.M)
            last = re.search(r'Last activity: (\d{4}-\d{2}-\d{2})', text)
            days = (date.today() - date.fromisoformat(last.group(1))).days if last else None
            out.append({'id': note.stem, 'title': title.group(1) if title else note.stem,
                        'department': slug(field('Department')), 'status': field('Status'),
                        'next': field('Next step'), 'path': field('Path').strip('`'),
                        'last_commit': last.group(1) if last else None, 'days': days})
        return out

    # ---------- goals and tasks ----------
    def _dir(self, kind: str) -> Path:
        return self.root / ('Tasks' if kind == 't' else 'Goals')

    def _list(self, kind: str) -> list[dict]:
        items = []
        for f in sorted(self._dir(kind).glob('*.md')):
            if not ID_RE.match(f.stem):
                continue
            try:
                meta, body = read_doc(f)
            except (yaml.YAMLError, UnicodeDecodeError):
                continue   # a half-synced or hand-broken file: skip, don't crash the board
            meta['id'] = f.stem
            meta['notes'] = body.strip()
            items.append(_jsonable(meta))
        return items

    def tasks(self) -> list[dict]:
        items = self._list('t')
        for t in items:     # agents often finish a task without the optional `done` time
            if t.get('status') == 'done' and not t.get('done') and t.get('updated'):
                t['done'] = t['updated']
        return items

    def goals(self) -> list[dict]:
        return self._list('g')

    def _path(self, kind: str, item_id: str) -> Path:
        if not ID_RE.match(item_id) or item_id[0] != kind:
            raise NotFound(item_id)
        p = self._dir(kind) / f'{item_id}.md'
        if not p.exists():
            raise NotFound(item_id)
        return p

    def _check(self, kind: str, meta: dict) -> None:
        org = self.org()
        depts = {d['id'] for d in org['departments']}
        owners = {a['id'] for a in org['agents']} | {org['owner']['id']}
        if not str(meta.get('title') or '').strip():
            raise Invalid('title is required')
        if meta.get('department') and meta['department'] not in depts:
            raise Invalid(f'unknown department: {meta["department"]}')
        if kind == 't':
            if meta.get('status') not in TASK_STATUSES:
                raise Invalid(f'status must be one of {TASK_STATUSES}')
            if meta.get('owner') and meta['owner'] not in owners:
                raise Invalid(f'unknown owner: {meta["owner"]}')
            if meta.get('project') and meta['project'] not in {p['id'] for p in self.projects()}:
                raise Invalid(f'unknown project: {meta["project"]}')
            if meta.get('goal'):
                self._path('g', meta['goal'])
        else:
            if meta.get('status') not in GOAL_STATUSES:
                raise Invalid(f'status must be one of {GOAL_STATUSES}')
        for key in ('due', 'target', 'snoozed'):
            if meta.get(key):
                try:
                    date.fromisoformat(str(meta[key]))
                except ValueError:
                    raise Invalid(f'{key} must be YYYY-MM-DD') from None

    # ---------- needs you ----------
    def needs(self, today: date | None = None) -> list[dict]:
        """Everything that waits for the owner, most urgent first. The owner's ordinary to-dos stay on the board."""
        org = self.org()
        today, names, me = today or date.today(), {a['id']: a['name'] for a in org['agents']}, org['owner']['id']
        out = []

        def add(key, kind, level, title, detail, task=None, agent=None):
            out.append({'key': key, 'kind': kind, 'level': level, 'title': title, 'detail': detail, 'task': task, 'agent': agent})

        for t in self.tasks():
            if t.get('status') == 'done' or str(t.get('snoozed') or '') > today.isoformat():
                continue
            owner = t.get('owner')
            who, agent = names.get(owner, 'Nobody' if not owner else owner), owner if owner in names else None
            try:
                days = (date.fromisoformat(str(t['due'])) - today).days if t.get('due') else None
            except ValueError:
                days = None
            when = None if days is None or days > SOON else 'Overdue' if days < 0 else 'Due today' if days == 0 else \
                'Due tomorrow' if days == 1 else f'Due in {days} days'
            title = str(t.get('title') or t['id'])
            if t.get('status') == 'blocked':
                add(f"blocked:{t['id']}", 'blocked', 'attention', title, f'{who} is blocked' if agent else 'Blocked', t['id'], agent)
            elif when:
                add(f"{'late' if days < 0 else 'due'}:{t['id']}", 'late' if days < 0 else 'due', 'attention', title,
                    when if owner == me else f'{when} · {who}', t['id'], agent)
        live = self.live()
        for s in live['sessions']:
            if s['state'] == 'waiting' and s['agent']:
                add(f"waiting:{s['agent']}:{s.get('since')}", 'waiting', 'attention', f"{names.get(s['agent'], s['agent'])} is waiting for you",
                    f"Open {'Orca' if s['app'] == 'orca' else 'its chat'} to answer", None, s['agent'])
        for i in (live['health'] or {}).get('issues', []):
            if i['key'].split(':')[0] not in ('blocked', 'late', 'due'):     # those come from the tasks above, always fresh
                task = i['key'].split(':')[-1] if ':t-' in i['key'] else None
                add(i['key'], 'stale' if task else 'broken', i['level'], i['text'], 'Found by the last check', task, i.get('agent'))
        rank = ['broken', 'waiting', 'blocked', 'late', 'due', 'stale']
        return sorted(out, key=lambda n: (n['level'] != 'problem', rank.index(n['kind'])))

    # ---------- activity ----------
    def activity(self, days: int = 7, now: datetime | None = None) -> list[dict]:
        """What everyone did lately, newest first, worked out from the task files and the commit list.

        Agents don't log anything extra. Each task appears once, as it stands now. Personal is left out."""
        since = (now or datetime.now(timezone.utc)) - timedelta(days=days)
        org = self.org()
        private = {a['id'] for a in org['agents'] if a['departments'] == ['personal']}
        projects = {p['id']: p for p in self.projects()}
        out = []

        def add(kind, key, at, who, title, detail, task=None, project=None, department=None):
            try:
                when = datetime.fromisoformat(str(at)).astimezone()
            except ValueError:
                return
            if when >= since:
                out.append((when, {'key': f'{kind}:{key}', 'kind': kind, 'at': when.isoformat(timespec='seconds'), 'agent': who,
                                   'title': title, 'detail': detail, 'task': task, 'project': project, 'department': department}))

        for t in self.tasks():
            if t.get('department') == 'personal' or t.get('owner') in private:
                continue
            who, title, status = t.get('owner') or t.get('updated_by'), str(t.get('title') or t['id']), t.get('status')
            rest = (t['id'], t.get('project'), t.get('department'))
            if status in ('done', 'doing', 'blocked'):
                add(status, t['id'], t.get('done') if status == 'done' and t.get('done') else t.get('updated'), who, title, last_note(t['notes']), *rest)
            if t.get('answered'):
                add('answered', t['id'], t['answered'], org['owner']['id'], title, '', *rest)
        try:
            commits = json.loads((self.root / 'Activity' / 'commits.json').read_text(encoding='utf-8'))['days']
        except (OSError, ValueError, KeyError, TypeError):
            commits = []
        for c in commits:
            p = projects.get(c.get('project'))
            if p and p['department'] != 'personal':
                n = c['count']
                add('commits', f"{c['project']}:{c['day']}", c['last'], None, f"{p['title']}: {n} commit{'' if n == 1 else 's'}",
                    ' · '.join(c['subjects']) + (f" · and {n - len(c['subjects'])} more" if n > len(c['subjects']) else ''),
                    None, p['id'], p['department'])
        return [item for _, item in sorted(out, key=lambda x: x[0], reverse=True)]

    def reply(self, item_id: str, text: str) -> dict:
        """The owner's answer to a task: goes into its notes, and a blocked task becomes workable again."""
        if not text.strip():
            raise Invalid('the reply is empty')
        path = self._path('t', item_id)
        meta, body = read_doc(path)
        at = now_iso()
        boss = self.org()['owner']
        meta.update(updated=at, updated_by=boss['id'], answered=at)
        if meta.get('status') == 'blocked':
            meta['status'] = 'todo'
        meta.pop('snoozed', None)
        write_doc(path, _clean(meta), f"{body.rstrip()}\n\n**{boss['name']}, {at[:10]} {at[11:16]}:** {text.strip()}\n".lstrip('\n'))
        return self.get('t', item_id)

    FIELDS = {'t': ('title', 'status', 'department', 'project', 'owner', 'goal', 'due', 'snoozed'),
              'g': ('title', 'status', 'department', 'target')}

    def create(self, kind: str, data: dict) -> dict:
        meta = {k: data.get(k) or None for k in self.FIELDS[kind]}
        meta['status'] = meta['status'] or ('todo' if kind == 't' else 'active')
        self._check(kind, meta)
        meta['created'] = meta['updated'] = now_iso()
        if kind == 't' and meta['status'] == 'done':
            meta['done'] = meta['created']
        meta['updated_by'] = data.get('updated_by') or self.org()['owner']['id']
        item_id = f'{kind}-{date.today():%Y%m%d}-{secrets.token_hex(2)}'
        write_doc(self._dir(kind) / f'{item_id}.md', _clean(meta), str(data.get('notes') or ''))
        return self.get(kind, item_id)

    def update(self, kind: str, item_id: str, data: dict) -> dict:
        path = self._path(kind, item_id)
        meta, body = read_doc(path)
        for k in self.FIELDS[kind]:
            if k in data:
                meta[k] = data[k] or None
        self._check(kind, meta)
        if 'notes' in data:
            body = str(data['notes'] or '')
        meta['updated'] = now_iso()
        meta['updated_by'] = data.get('updated_by') or self.org()['owner']['id']
        if kind == 't' and meta.get('status') == 'done' and not meta.get('done'):
            meta['done'] = meta['updated']
        write_doc(path, _clean(meta), body)
        return self.get(kind, item_id)

    def archive(self, kind: str, item_id: str) -> None:
        """Move out of the board into .archive/ (kept, synced, restorable)."""
        path = self._path(kind, item_id)
        dest = path.parent / '.archive' / path.name
        dest.parent.mkdir(exist_ok=True)
        os.replace(path, dest)

    def get(self, kind: str, item_id: str) -> dict:
        meta, body = read_doc(self._path(kind, item_id))
        meta['id'] = item_id
        meta['notes'] = body.strip()
        return _jsonable(meta)


DATED = re.compile(r'^[-*\s]*(?:\*\*)?(?:[^,*:]{1,40}, )?\d{4}-\d{2}-\d{2}(?: \d{2}:\d{2})?(?: \([^)]*\))?\s*(?::|\u2014|-)\s*(?:\*\*)?\s*(.+)$')


def last_note(notes: str, most: int = 200) -> str:
    """The newest dated line of a task's notes, as plain text cut at the end of a sentence."""
    found = [m.group(1) for line in notes.splitlines() if (m := DATED.match(line))]
    if not found:
        return ''
    text = re.sub(r'^done[.:]\s+', '', re.sub(r'[*`]', '', found[-1]).strip(), flags=re.I)
    text = text[:1].upper() + text[1:]
    if len(text) <= most:
        return text
    cut = text[:most]
    end = max(cut.rfind(e) for e in ('. ', '? ', '! '))
    return cut[:end + 1] if end > 40 else cut.rsplit(' ', 1)[0].rstrip(',;:') + '\u2026'


def _clean(meta: dict) -> dict:
    return {k: (v.isoformat() if isinstance(v, date) else v) for k, v in meta.items() if v not in (None, '')}


def _jsonable(meta: dict) -> dict:
    return {k: (v.isoformat() if isinstance(v, (date, datetime)) else v) for k, v in meta.items()}
