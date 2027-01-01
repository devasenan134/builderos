import importlib.util
import json
import sqlite3
import time
from pathlib import Path

import pytest

spec = importlib.util.spec_from_file_location('live', Path(__file__).parents[2] / 'reporter' / 'live.py')
live = importlib.util.module_from_spec(spec)
spec.loader.exec_module(live)

NOW = time.time()
KNOWN = [('/code/app', 'app')]


def store(path: Path, title='Bot Chat', lease=None, cwd='/code/app/src'):
    path.parent.mkdir(parents=True, exist_ok=True)
    c = sqlite3.connect(path)
    c.executescript('create table sessions(id, title, cwd); create table messages(session_id, role, timestamp);'
                    'create table session_turn_leases(conversation_id, holder, acquired_at, expires_at);')
    c.execute('insert into sessions values (?,?,?)', ('s1', title, cwd))
    c.execute("insert into messages values ('s1','user',?)", (NOW - 90,))
    if lease:
        c.execute("insert into session_turn_leases values ('s1','x',?,?)", (NOW, NOW + lease))
    c.commit()
    c.close()


def gateway(home: Path, *profiles):
    (home / 'gateway_state.json').write_text(json.dumps({'gateway_state': 'running', 'served_profiles': profiles}))


def test_running_turn_is_working(tmp_path):
    store(tmp_path / 'state.db', lease=200)
    gateway(tmp_path, 'default')
    assert live.hermes(tmp_path, KNOWN, NOW, {'robin'}) == [
        {'agent': 'hermes', 'project': 'app', 'state': 'working', 'permanent': True, 'app': 'hermes', 'since': int(NOW - 90)}]


def test_expired_lease_is_only_ready(tmp_path):
    store(tmp_path / 'state.db', lease=-5)
    gateway(tmp_path, 'default')
    assert [s['state'] for s in live.hermes(tmp_path, KNOWN, NOW, {'robin'})] == ['ready']


def test_ready_needs_a_running_gateway(tmp_path):
    store(tmp_path / 'profiles/scout/state.db')
    assert live.hermes(tmp_path, KNOWN, NOW, {'robin'}) == []


def test_personal_is_never_reported(tmp_path):
    store(tmp_path / 'profiles/robin/state.db', lease=200)
    gateway(tmp_path, 'robin')
    assert live.hermes(tmp_path, KNOWN, NOW, {'robin'}) == []


@pytest.mark.parametrize('last, working', [
    ({'type': 'assistant', 'message': {'stop_reason': 'tool_use'}}, True),
    ({'type': 'user', 'message': {}}, True),
    ({'type': 'assistant', 'message': {'stop_reason': 'end_turn'}}, False)])
def test_claude_turns(tmp_path, last, working):
    log = tmp_path / '.claude/projects/x/a.jsonl'
    log.parent.mkdir(parents=True)
    log.write_text(json.dumps({**last, 'cwd': '/code/app'}) + '\n' + json.dumps({'type': 'cost-state'}) + '\n')
    assert bool(live.claude(tmp_path, KNOWN, NOW + 60)) is working
    assert live.claude(tmp_path, KNOWN, NOW + 5000) == []


def test_orca_bot_is_recognised(tmp_path):
    log = tmp_path / '.claude/projects/x/a.jsonl'
    log.parent.mkdir(parents=True)
    log.write_text(json.dumps({'type': 'user', 'cwd': '/Users/me/.orca/bots/quill'}))
    s = live.claude(tmp_path, KNOWN, NOW)[0]
    assert (s['agent'], s['app'], s['permanent']) == ('quill', 'orca', True)


def test_paths(tmp_path):
    assert live.norm('`windows-pc:C:/Users/me/Work`') == live.norm('C:\\Users\\me\\Work\\')
    assert live.project_of('/code/application', KNOWN) is None
    (tmp_path / '.git').write_text('gitdir: /code/app/.git/worktrees/fix\n')
    assert live.project_of(str(tmp_path), KNOWN) == 'app'
