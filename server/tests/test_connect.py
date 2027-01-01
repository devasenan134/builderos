import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / 'reporter'))
import connect  # noqa: E402


def test_hermes_hook_is_added_once_and_removed_cleanly(tmp_path):
    cfg = tmp_path / 'config.yaml'
    cfg.write_text('model: x\n')
    assert connect.hermes(tmp_path, False) == connect.hermes(tmp_path, False) == 'connected'
    assert cfg.read_text().count('pre_llm_call') == 1
    allow = tmp_path / 'shell-hooks-allowlist.json'
    assert json.loads(allow.read_text())['approvals'] == [{'event': 'pre_llm_call', 'command': connect.COMMAND}]
    connect.hermes(tmp_path, True)
    assert cfg.read_text() == 'model: x\n' and json.loads(allow.read_text())['approvals'] == []


def test_existing_hooks_are_never_touched(tmp_path):
    (tmp_path / 'config.yaml').write_text('hooks:\n  pre_llm_call: []\n')
    assert 'by hand' in connect.hermes(tmp_path, False)
    assert not (tmp_path / 'shell-hooks-allowlist.json').exists()


def test_claude_keeps_other_hooks(tmp_path, monkeypatch):
    monkeypatch.setattr(connect, 'HOME', tmp_path)
    s = tmp_path / 'settings.json'
    other = {'hooks': [{'type': 'command', 'command': 'orca'}]}
    s.write_text(json.dumps({'theme': 'dark', 'hooks': {'UserPromptSubmit': [other]}}))
    connect.claude(s, False); connect.claude(s, False)
    d = json.loads(s.read_text())
    assert d['theme'] == 'dark' and len(d['hooks']['UserPromptSubmit']) == 2
    connect.claude(s, True)
    assert json.loads(s.read_text())['hooks']['UserPromptSubmit'] == [other]


def test_a_copied_profile_is_pointed_at_this_copy(tmp_path):
    cfg = tmp_path / 'config.yaml'
    cfg.write_text('hooks:\n  pre_llm_call:\n  - command: \'"/usr/bin/python3"\n      "/old place/team.py"\'\n    timeout: 10\n')
    assert connect.hermes(tmp_path, False) == connect.hermes(tmp_path, False) == 'connected'
    assert '/old place/' not in cfg.read_text() and cfg.read_text().count(connect.COMMAND) == 1
