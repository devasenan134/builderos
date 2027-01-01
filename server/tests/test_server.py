"""Store and API tests against a throwaway copy of the Hermes folder layout."""
import textwrap
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

ORG = textwrap.dedent("""\
    # Org

    **Owner:** Alex

    ## Departments

    | Department | Agent | Machine | Owns | Workspace |
    |---|---|---|---|---|
    | **Engineering** | Hermes (default) | MacBook | Projects | `Documents/Hermes/Hermes` |
    | **Career** | Scout | Omen | Job search | `Documents/Hermes/Scout` |
    | **Career** | Quill (Orca) | MacBook | LinkedIn | `~/.orca/bots/quill` |

    ## Projects by department
    """)

PROJECT = textwrap.dedent("""\
    # R1

    **Path:** `~/Documents/code/R1`
    **Department:** Engineering
    **Status:** building
    **Next step:** wire the ESP32

    ## Facts
    <!-- FACTS:START -->
    - Last activity: 2026-12-02 · quiet
    <!-- FACTS:END -->
    """)


@pytest.fixture
def client(tmp_path, monkeypatch):
    (tmp_path / 'ORG.md').write_text(ORG)
    (tmp_path / 'Projects').mkdir()
    (tmp_path / 'Projects' / 'r1.md').write_text(PROJECT)
    (tmp_path / 'Projects' / 'PROJECTS.md').write_text('# index')
    monkeypatch.setenv('BUILDEROS_ROOT', str(tmp_path))
    monkeypatch.setenv('BUILDEROS_DOWNLOADS', str(tmp_path / 'dl'))
    monkeypatch.delenv('BUILDEROS_REQUIRE_ACCESS', raising=False)
    import importlib
    import app.main as main
    importlib.reload(main)
    return TestClient(main.app), tmp_path


def test_state_reads_org_and_projects(client):
    c, _ = client
    s = c.get('/api/state').json()
    assert [d['id'] for d in s['departments']] == ['engineering', 'career']
    career = next(d for d in s['departments'] if d['id'] == 'career')
    assert career['agents'] == ['scout', 'quill']
    quill = next(a for a in s['agents'] if a['id'] == 'quill')
    assert quill['platform'] == 'orca'
    assert s['projects'] == [{'id': 'r1', 'title': 'R1', 'department': 'engineering', 'status': 'building',
                              'next': 'wire the ESP32', 'path': '~/Documents/code/R1',
                              'last_commit': '2026-12-02', 'days': s['projects'][0]['days']}]


def test_task_roundtrip_is_a_plain_markdown_file(client):
    c, root = client
    g = c.post('/api/goals', json={'title': 'Land a role', 'department': 'career', 'target': '2027-03-31'}).json()
    t = c.post('/api/tasks', json={'title': 'Tailor Senstar résumé', 'department': 'career', 'owner': 'scout',
                                   'goal': g['id'], 'notes': 'Use CVE V2.1'}).json()
    assert t['status'] == 'todo' and t['updated_by'] == 'alex'

    f = root / 'Tasks' / f"{t['id']}.md"
    text = f.read_text()
    assert text.startswith('---\n') and 'owner: scout' in text and text.rstrip().endswith('Use CVE V2.1')

    # An agent edits the file by hand; the API sees it.
    f.write_text(text.replace('status: todo', 'status: doing').replace('updated_by: alex', 'updated_by: scout'))
    again = c.get('/api/state').json()['tasks'][0]
    assert again['status'] == 'doing' and again['updated_by'] == 'scout'

    done = c.patch(f"/api/tasks/{t['id']}", json={'status': 'done'}).json()
    assert done['done'] and done['notes'] == 'Use CVE V2.1'


def test_validation(client):
    c, _ = client
    assert c.post('/api/tasks', json={'title': ''}).status_code == 422
    assert c.post('/api/tasks', json={'title': 'x', 'status': 'later'}).status_code == 422
    assert c.post('/api/tasks', json={'title': 'x', 'owner': 'nobody'}).status_code == 422
    assert c.post('/api/tasks', json={'title': 'x', 'project': 'nope'}).status_code == 422
    assert c.post('/api/tasks', json={'title': 'x', 'due': '31/12/2026'}).status_code == 422
    assert c.patch('/api/tasks/../../ORG', json={'title': 'x'}).status_code == 404
    assert c.patch('/api/tasks/t-20270101-zzzz', json={'title': 'x'}).status_code == 404


def test_archive_keeps_the_file(client):
    c, root = client
    t = c.post('/api/tasks', json={'title': 'old'}).json()
    assert c.delete(f"/api/tasks/{t['id']}").status_code == 204
    assert (root / 'Tasks' / '.archive' / f"{t['id']}.md").exists()
    assert c.get('/api/state').json()['tasks'] == []


def test_broken_file_does_not_break_the_board(client):
    c, root = client
    (root / 'Tasks').mkdir(exist_ok=True)
    (root / 'Tasks' / 't-20270101-abcd.md').write_text('---\ntitle: [unclosed\n---\n')
    c.post('/api/tasks', json={'title': 'fine'})
    assert [t['title'] for t in c.get('/api/state').json()['tasks']] == ['fine']


def test_access_gate(tmp_path, monkeypatch):
    (tmp_path / 'ORG.md').write_text(ORG)
    monkeypatch.setenv('BUILDEROS_ROOT', str(tmp_path))
    monkeypatch.setenv('BUILDEROS_REQUIRE_ACCESS', '1')
    import importlib
    import app.main as main
    importlib.reload(main)
    c = TestClient(main.app)
    assert c.get('/api/health').status_code == 200
    assert c.get('/api/state').status_code == 403
    assert c.get('/api/state', headers={'Cf-Access-Jwt-Assertion': 'x'}).status_code == 200


def test_downloads(client):
    import json
    c, root = client
    assert c.get('/download/android').status_code == 404
    (root / 'dl').mkdir()
    (root / 'dl' / 'BuilderOS-0.1.0.apk').write_bytes(b'PK')
    (root / 'dl' / 'releases.json').write_text(json.dumps({'android': {'version': '0.1.0', 'file': 'BuilderOS-0.1.0.apk'}}))
    r = c.get('/download/android')
    assert r.status_code == 200 and r.content == b'PK'
    assert 'Android app' in c.get('/').text


def test_live_merges_machines_and_drops_quiet_ones(client):
    import json
    import time
    c, root = client
    assert c.get('/api/live').json() == {'sessions': [], 'machines': [], 'health': None}
    (root / 'Live').mkdir()
    now = int(time.time())
    s = {'agent': 'scout', 'project': None, 'state': 'working', 'permanent': True, 'app': 'hermes', 'since': now}
    (root / 'Live/omen.json').write_text(json.dumps({'machine': 'omen', 'at': now, 'sessions': [s]}))
    (root / 'Live/mac.json').write_text(json.dumps({'machine': 'mac', 'at': now - 900, 'sessions': [s]}))
    (root / 'Live/broken.json').write_text('{')
    assert c.get('/api/live').json() == {'sessions': [{**s, 'machine': 'omen'}], 'machines': ['omen'], 'health': None}


def test_health_and_coordinator(client):
    import json
    import time
    c, root = client
    (root / 'Live').mkdir(exist_ok=True)
    now, path = int(time.time()), root / 'Live/health.json'
    path.write_text(json.dumps({'at': now, 'level': 'ok', 'issues': []}))
    assert c.get('/api/live').json()['health'] == {'at': now, 'level': 'ok', 'issues': []}
    path.write_text(json.dumps({'at': now - 9000, 'level': 'ok', 'issues': []}))
    assert c.get('/api/live').json()['health'] is None
    assert c.get('/api/state').json()['coordinator'] is None
    agent = c.get('/api/state').json()['agents'][0]
    org = root / 'ORG.md'
    org.write_text(org.read_text() + f"\n**Coordinator:** {agent['name']}\n")
    assert c.get('/api/state').json()['coordinator'] == agent['id']


def test_renamed_default_profile_keeps_its_id(client):
    c, root = client
    org = root / 'ORG.md'
    org.write_text(org.read_text().replace('Hermes (default)', 'Atlas (default)') + '\n**Coordinator:** Atlas\n')
    s = c.get('/api/state').json()
    assert {a['id']: a['name'] for a in s['agents']}['hermes'] == 'Atlas'
    assert s['coordinator'] == 'hermes'


def test_needs_and_reply(client):
    import json
    import time
    from datetime import date, timedelta
    c, root = client
    day = lambda n: (date.today() + timedelta(days=n)).isoformat()     # noqa: E731
    new = lambda **k: c.post('/api/tasks', json=k).json()['id']        # noqa: E731
    before = {n['key'] for n in c.get('/api/needs').json()}
    stuck = new(title='Stuck', status='blocked', owner='scout', notes='Which one?')
    late, soon = new(title='Late', owner='alex', due=day(-1)), new(title='Soon', owner='scout', due=day(1))
    new(title='Far', owner='alex', due=day(30)); new(title='Plain', owner='alex')
    (root / 'Live').mkdir(exist_ok=True)
    (root / 'Live/mac.json').write_text(json.dumps({'machine': 'mac', 'at': int(time.time()), 'sessions': [
        {'agent': 'scout', 'project': None, 'state': 'waiting', 'permanent': True, 'app': 'orca', 'since': 5}]}))
    (root / 'Live/health.json').write_text(json.dumps({'at': int(time.time()), 'level': 'problem', 'issues': [
        {'key': 'sync', 'level': 'problem', 'text': 'Sync is down', 'agent': None},
        {'key': f'blocked:{stuck}', 'level': 'attention', 'text': 'old copy', 'agent': 'scout'}]}))
    got = [n for n in c.get('/api/state').json()['needs'] if n['key'] not in before]
    assert [(n['kind'], n['title']) for n in got] == [
        ('broken', 'Sync is down'), ('waiting', 'Scout is waiting for you'), ('blocked', 'Stuck'), ('late', 'Late'), ('due', 'Soon')]
    assert got[4]['detail'] == 'Due tomorrow · Scout'

    t = c.post(f'/api/tasks/{stuck}/reply', json={'text': 'The second one'}).json()
    assert t['status'] == 'todo' and t['answered'] and t['notes'].startswith('Which one?') and t['notes'].endswith('The second one')
    assert c.post(f'/api/tasks/{stuck}/reply', json={'text': ' '}).status_code == 422
    assert c.patch(f'/api/tasks/{late}', json={'snoozed': day(1)}).status_code == 200
    assert c.patch(f'/api/tasks/{late}', json={'snoozed': 'soon'}).status_code == 422
    assert [n['title'] for n in c.get('/api/needs').json() if n['key'] not in before] == ['Sync is down', 'Scout is waiting for you', 'Soon']
