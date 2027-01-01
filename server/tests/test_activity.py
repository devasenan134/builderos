"""The activity feed is worked out from task files and the commit list."""
import json
from datetime import datetime

from app.store import Store, last_note

NOW = datetime.fromisoformat('2027-01-02T12:00:00-05:00')
ORG = """**Owner:** Alex

## Departments

| Department | Agent | Machine | Owns | Workspace |
|---|---|---|---|---|
| **Career** | Scout | Omen | Jobs | x |
| **Personal** | Robin | Omen | Private | x |
"""


def setup(root, **tasks):
    (root / 'ORG.md').write_text(ORG)
    for d in ('Tasks', 'Projects', 'Activity'):
        (root / d).mkdir()
    (root / 'Projects' / 'r1.md').write_text('# R1\n\n**Department:** Engineering\n')
    for i, (name, (meta, notes)) in enumerate(tasks.items()):
        lines = ''.join(f"{k}: '{v}'\n" for k, v in {'title': name, **meta}.items())
        (root / 'Tasks' / f't-20270101-000{i}.md').write_text(f'---\n{lines}---\n{notes}\n')
    return Store(root)


def test_each_task_once_newest_first(tmp_path):
    s = setup(tmp_path,
              Old=({'status': 'done', 'owner': 'scout', 'updated': '2026-12-01T10:00:00-05:00'}, ''),
              Waiting=({'status': 'todo', 'owner': 'scout', 'updated': '2027-01-02T09:00:00-05:00'}, ''),
              # Edited after it was finished: the day it was finished is what counts.
              Done=({'status': 'done', 'owner': 'scout', 'done': '2027-01-01T10:00:00-05:00', 'updated': '2027-01-02T11:00:00-05:00'}, '2027-01-01: done. Sent it.'),
              Stuck=({'status': 'blocked', 'owner': 'scout', 'updated': '2027-01-02T15:00:00+00:00'}, '- 2027-01-02 (Scout): Which one?'),
              Answered=({'status': 'todo', 'owner': 'scout', 'updated': '2027-01-02T09:30:00-05:00', 'answered': '2027-01-02T09:30:00-05:00'}, ''))
    got = [(a['kind'], a['title'], a['agent'], a['detail']) for a in s.activity(now=NOW)]
    assert got == [('blocked', 'Stuck', 'scout', 'Which one?'), ('answered', 'Answered', 'alex', ''), ('done', 'Done', 'scout', 'Sent it.')]


def test_personal_never_appears(tmp_path):
    s = setup(tmp_path, A=({'status': 'done', 'owner': 'robin', 'updated': '2027-01-02T09:00:00-05:00'}, ''),
              B=({'status': 'done', 'owner': 'alex', 'department': 'personal', 'updated': '2027-01-02T09:00:00-05:00'}, ''))
    assert s.activity(now=NOW) == []


def test_commits_are_one_entry_per_project_and_day(tmp_path):
    s = setup(tmp_path)
    (tmp_path / 'Activity' / 'commits.json').write_text(json.dumps({'days': [
        {'project': 'r1', 'day': '2027-01-02', 'count': 3, 'last': '2027-01-02T10:00:00-05:00', 'subjects': ['add purr', 'fix nap']},
        {'project': 'gone', 'day': '2027-01-02', 'count': 1, 'last': '2027-01-02T10:00:00-05:00', 'subjects': ['x']}]}))
    a, = s.activity(now=NOW)
    assert (a['title'], a['detail'], a['agent'], a['project']) == ('R1: 3 commits', 'add purr · fix nap · and 1 more', None, 'r1')
    (tmp_path / 'Activity' / 'commits.json').write_text('{half')
    assert s.activity(now=NOW) == []


def test_last_note():
    assert last_note('Goal of this.\n\n2027-01-01: one\n- 2027-01-02 \u2014 wrote `a.md`') == 'Wrote a.md'
    assert last_note('**Alex, 2027-01-02 09:30:** yes, go') == 'Yes, go'
    assert last_note('no dates here') == ''
    long = last_note('2027-01-01: ' + 'A first sentence that is long enough to keep on its own. ' + 'word ' * 80)
    assert long == 'A first sentence that is long enough to keep on its own.'


def test_a_finished_task_always_has_a_time(tmp_path):
    s = setup(tmp_path, A=({'status': 'done', 'owner': 'scout', 'updated': '2027-01-02T09:00:00-05:00'}, ''))
    assert s.tasks()[0]['done'] == '2027-01-02T09:00:00-05:00'
