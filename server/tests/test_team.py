import io
import json
import os
import sys
import time
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / 'reporter'))
import live  # noqa: E402
import team  # noqa: E402
from test_watch import NOW, docs, task  # noqa: E402


def setup(tmp_path):
    root = docs(tmp_path)
    (root / 'Live/mac.json').write_text(json.dumps({'machine': 'mac', 'at': NOW, 'sessions': [
        {'agent': 'hermes', 'project': 'r1', 'state': 'working', 'app': 'hermes', 'since': NOW},
        {'agent': 'workspace-cleanup', 'project': None, 'state': 'waiting', 'app': 'orca', 'since': None},
        {'agent': None, 'project': 'tapper', 'state': 'working', 'app': 'codex', 'since': None}]}))
    stamp = datetime.fromtimestamp(NOW).astimezone().isoformat()
    task(root, 'a', title='Fix it', status='doing', owner='scout', project='job-search')
    task(root, 'b', title='Shipped', status='done', owner='hermes', updated_by='hermes', done=stamp)
    task(root, 'c', title='Secret', status='doing', owner='robin', department='personal')
    task(root, 'd', title='Old', status='done', owner='hermes', updated_by='hermes', done='2026-01-01T10:00:00-05:00')
    return root


def test_brief_says_what_others_do(tmp_path):
    text = team.brief('scout', setup(tmp_path), NOW)
    assert 'Hermes (MacBook): working on r1' in text and 'Codex (MacBook): working on tapper' in text
    assert 'Workspace cleanup (MacBook): waiting for Alex' in text
    assert '[doing] Fix it' in text and 'Hermes: Shipped' in text
    assert 'Secret' not in text and 'Old' not in text


def test_an_agent_is_not_told_about_itself(tmp_path):
    text = team.brief('hermes', setup(tmp_path), NOW)
    assert 'working on r1' not in text and 'Shipped' not in text and 'Scout on job-search: Fix it' in text


def run(monkeypatch, capsys, root, payload):
    monkeypatch.setattr(team, 'DOCS', root)
    monkeypatch.setattr(team, 'brief', lambda me, _b=team.brief: _b(me, root, NOW))
    monkeypatch.setattr(sys, 'argv', ['team.py'])
    monkeypatch.setattr(sys, 'stdin', io.StringIO(json.dumps(payload)))
    team.main()
    return capsys.readouterr().out


def test_hook_speaks_each_apps_language_and_not_twice(tmp_path, monkeypatch, capsys):
    root = setup(tmp_path)
    monkeypatch.setattr(team.tempfile, 'gettempdir', lambda: str(tmp_path))
    first = {'hook_event_name': 'pre_llm_call', 'profile': 'scout', 'session_id': 's1'}
    assert 'Fix it' in json.loads(run(monkeypatch, capsys, root, first))['context']
    monkeypatch.undo(); monkeypatch.setattr(team.tempfile, 'gettempdir', lambda: str(tmp_path))
    assert run(monkeypatch, capsys, root, first) == ''
    monkeypatch.undo(); monkeypatch.setattr(team.tempfile, 'gettempdir', lambda: str(tmp_path))
    bot = {'hook_event_name': 'UserPromptSubmit', 'cwd': '/Users/x/.orca/bots/workspace-cleanup', 'session_id': 's2'}
    out = json.loads(run(monkeypatch, capsys, root, bot))['hookSpecificOutput']
    assert out['hookEventName'] == 'UserPromptSubmit' and 'waiting for Alex' not in out['additionalContext']
    monkeypatch.undo(); monkeypatch.setattr(team.tempfile, 'gettempdir', lambda: str(tmp_path))
    assert run(monkeypatch, capsys, root, {'hook_event_name': 'pre_llm_call', 'profile': 'robin', 'session_id': 's3'}) == ''


def test_project_comes_from_the_one_task_in_progress(tmp_path):
    root = setup(tmp_path)
    assert live.current_projects(root) == {'scout': 'job-search'}
    task(root, 'e', title='Second', status='doing', owner='scout', project='my-portfolio')
    assert live.current_projects(root) == {}


def test_orca_states():
    w = lambda bot, *states: {'path': f'/Users/x/.orca/bots/{bot}', 'agents': [{'state': s, 'stateStartedAt': 5000, 'prompt': 'private'} for s in states]}  # noqa: E731
    got = live.orca_states({'result': {'worktrees': [w('quill', 'done', 'working'), w('clean', 'done'), w('ask', 'waiting'), {'path': '/Users/x', 'agents': [{'state': 'working'}]}]}})
    assert got == {'quill': ('working', 5.0), 'clean': ('ready', 5.0), 'ask': ('waiting', 5.0)}


def test_codex_turn(tmp_path):
    log = tmp_path / '.codex/sessions/2027/01/01/a.jsonl'
    log.parent.mkdir(parents=True)
    head = json.dumps({'type': 'session_meta', 'payload': {'cwd': '/code/r1'}}) + '\n'
    start, end = ('{"type":"event_msg","payload":{"type":"%s"}}\n' % s for s in ('task_started', 'task_complete'))
    log.write_text(head + start)
    found = live.codex(tmp_path, [('/code/r1', 'r1')], time.time())
    assert [(s['project'], s['app'], s['state']) for s in found] == [('r1', 'codex', 'working')]
    log.write_text(head + start + end)
    assert live.codex(tmp_path, [], time.time()) == []


def test_orca_folders_are_named_by_the_org_chart(tmp_path):
    (tmp_path / 'ORG.md').write_text('| Department | Agent | Machine | Owns | Workspace |\n|---|---|---|---|---|\n'
                                     '| **Career** | Scout | Omen | x | `Scout` |\n| **Operations** | Tidy (Orca) | MacBook | x | `~/.orca/bots/workspace-cleanup` |\n')
    assert live.org_bots(tmp_path) == {'workspace-cleanup': 'tidy'}


def test_each_machines_default_profile_is_its_own_agent(tmp_path):
    (tmp_path / 'ORG.md').write_text('| Department | Agent | Machine | Owns | Workspace |\n|---|---|---|---|---|\n'
                                     '| **Engineering** | Atlas (default) | MacBook | x | y |\n| **Engineering** | Forge (default) | Omen | x | y |\n')
    assert [live.default_agent(tmp_path, m) for m in ('mac', 'omen')] == ['hermes', 'forge']
    assert live.org_names(tmp_path) == {'hermes': 'Atlas', 'forge': 'Forge'}
    assert live.default_agent(tmp_path / 'missing', 'omen') == 'hermes'


def test_workspace_can_be_anywhere(tmp_path, monkeypatch):
    monkeypatch.setattr(live, '__file__', str(tmp_path / 'live.py'))
    monkeypatch.delenv('BUILDEROS_ROOT', raising=False)
    assert live.workspace() == live.HOME / 'Documents' / 'Hermes'
    (tmp_path / 'workspace.txt').write_text('/srv/work\n')
    assert live.workspace() == Path('/srv/work')
    monkeypatch.setenv('BUILDEROS_ROOT', '/other')
    assert live.workspace() == Path('/other')


def test_private_agents_come_from_the_org_chart_and_fail_closed(tmp_path):
    import pytest
    root = docs(tmp_path)
    assert live.private(root) == {'robin'} and live.owner_name(root) == 'Alex'
    (root / 'ORG.md').unlink()
    with pytest.raises(OSError):
        live.private(root)
