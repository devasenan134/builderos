import json
import sys
import time
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / 'reporter'))
import watch  # noqa: E402

NOW = time.time()
ORG = '''**Owner:** Alex

| Department | Agent | Machine | Owns | Workspace |
|---|---|---|---|---|
| **Engineering** | Hermes (default) | MacBook + Omen | x | y |
| **Operations** | Workspace cleanup (Orca) | MacBook | x | y |
| **Career** | Scout | Omen | x | y |
| **Personal** | Robin | Omen | x | y |
'''


def docs(tmp_path, mac=('hermes', 'workspace-cleanup'), omen=('hermes', 'scout'), omen_age=0):
    (tmp_path / 'ORG.md').write_text(ORG)
    (tmp_path / 'Live').mkdir()
    (tmp_path / 'Tasks').mkdir()
    for m, agents, age in (('mac', mac, 0), ('omen', omen, omen_age)):
        (tmp_path / f'Live/{m}.json').write_text(json.dumps({'machine': m, 'at': NOW - age, 'sessions': [{'agent': a} for a in agents]}))
    return tmp_path


def task(root, name, **fields):
    (root / f'Tasks/t-{name}.md').write_text('---\n' + '\n'.join(f'{k}: {v}' for k, v in fields.items()) + '\n---\n')


def keys(issues):
    return [i['key'] for i in issues]


def test_all_well(tmp_path):
    assert watch.check_live(docs(tmp_path), NOW) == []
    assert watch.level([]) == 'ok'


def test_missing_agent_is_named_and_robin_never_is(tmp_path):
    found = watch.check_live(docs(tmp_path, omen=('hermes',)), NOW)
    assert keys(found) == ['agent:scout:omen'] and found[0]['agent'] == 'scout'


def test_silent_machine_is_one_problem(tmp_path):
    found = watch.check_live(docs(tmp_path, omen=(), omen_age=900), NOW)
    assert keys(found) == ['machine:omen'] and '15 min' in found[0]['text']


def test_tasks(tmp_path, monkeypatch):
    root = docs(tmp_path)
    today = date(2027, 1, 1)
    task(root, 'a', department='operations', title="'Decide: job'", status='todo', owner='alex', due="'2027-01-04'")
    task(root, 'b', department='operations', title='Later', status='todo', due='2027-01-11')
    task(root, 'c', department='operations', title='Late', status='doing', owner='scout', due='2026-12-30', updated='2026-12-20T10:00:00-05:00')
    task(root, 'd', department='operations', title='Stuck', status='blocked', owner='scout')
    task(root, 'e', department='operations', title='Done', status='done', due='2026-12-01')
    task(root, 'f', title='Private', status='blocked', department='personal')
    task(root, 'g', title='Job', status='blocked', owner='scout', department='career', due='2027-01-02')     # Scout's to raise
    monkeypatch.setattr(watch, 'MINE', {'operations'})
    found = watch.check_tasks(root, today)
    assert keys(found) == ['due:t-a', 'late:t-c', 'stale:t-c', 'blocked:t-d']
    assert found[0]['text'] == 'Due in 3 days: Decide: job' and found[0]['agent'] is None


def test_speaks_only_about_changes():
    a, b = watch.issue('sync', 'problem', 'Sync down'), watch.issue('due:x', 'attention', 'Due soon')
    assert watch.message([a, b], {'due:x': 'Due soon'}, False) == '- Sync down'
    assert watch.message([a], {'sync': 'Sync down'}, False) == ''
    assert watch.message([], {'sync': 'Sync down', 'due:x': 'Due soon'}, False) == '- Fixed: Sync down'
    assert 'nothing needs you' in watch.message([], {}, True)


def test_a_blip_is_not_reported():
    a, n = watch.issue('mini', 'problem', 'x'), watch.issue('blocked:t', 'attention', 'y')
    assert keys(watch.confirmed([a, n], [], {})) == ['blocked:t']
    assert keys(watch.confirmed([a, n], ['mini'], {})) == ['mini', 'blocked:t']
