"""The demo workspace must load cleanly: it is the first thing a newcomer sees."""
import subprocess
import sys
from pathlib import Path

from app.store import Store

DEMO = Path(__file__).parents[2] / 'examples' / 'demo.py'


def test_demo_workspace(tmp_path):
    root = tmp_path / 'w'
    assert subprocess.run([sys.executable, DEMO, root]).returncode == 0
    s = Store(root)
    org = s.org()
    assert (org['coordinator'], org['owner']['name'], len(org['departments'])) == ('atlas', 'Alex', 4)
    names = {a['id'] for a in org['agents']} | {'alex'}
    assert {t['owner'] for t in s.tasks()} <= names and len(s.tasks()) == 13
    assert {n['kind'] for n in s.needs()} >= {'blocked', 'due', 'waiting'} and s.activity()
    assert subprocess.run([sys.executable, DEMO, root], capture_output=True).returncode != 0      # never overwrites
