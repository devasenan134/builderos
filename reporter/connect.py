#!/usr/bin/env python3
"""Connect this machine's agents to the team brief (team.py), and Claude Code to shared memory.

  connect.py            add the hooks; safe to run again
  connect.py --remove   take the team brief out again

Every file it changes is copied to <file>.bak-builderos first. The Personal department's
agent is left alone.
"""
from __future__ import annotations

import json
import re
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from live import DOCS, HERMES, HOME, WINDOWS, private  # noqa: E402

HERE = Path(__file__).resolve().parent
PYTHON = Path(sys.executable).with_name('python.exe') if WINDOWS else Path('/usr/bin/python3')
COMMAND = f'"{PYTHON.as_posix()}" "{(HERE / "team.py").as_posix()}"'
BLOCK = f"""
# BuilderOS: tells this agent what the rest of the team is doing (reporter/connect.py)
hooks:
  pre_llm_call:
    - command: '{COMMAND}'
      timeout: 10
# end BuilderOS
"""
OURS = re.compile(r'\n# BuilderOS: tells this agent.*?# end BuilderOS\n', re.S)


def save(path: Path, text: str) -> None:
    if path.exists():
        shutil.copy2(path, path.with_name(path.name + '.bak-builderos'))
    path.write_text(text, encoding='utf-8')


def hermes(home: Path, remove: bool) -> str:
    config, allow = home / 'config.yaml', home / 'shell-hooks-allowlist.json'
    text = config.read_text(encoding='utf-8')
    clean = OURS.sub('', text)
    if not remove:      # a profile copied from another one carries the hook without our markers
        clean = re.sub(r'"[^"\n]*python[^"\n]*"\s+"[^"\n]*/team\.py"', lambda _: COMMAND, clean)
    if not remove and COMMAND not in clean and re.search(r'^hooks:', clean, re.M):
        return 'already has its own hooks; add the command by hand'
    new = clean if remove or COMMAND in clean else clean.rstrip('\n') + '\n' + BLOCK
    if new != text:
        save(config, new)
    d = json.loads(allow.read_text(encoding='utf-8')) if allow.exists() else {}
    kept = [a for a in d.get('approvals', []) if not re.search(r'/team\.py"$', a.get('command') or '')]
    d['approvals'] = kept if remove else [*kept, {'event': 'pre_llm_call', 'command': COMMAND}]
    save(allow, json.dumps(d, indent=2))
    return 'removed' if remove else 'connected'


def claude(path: Path, remove: bool) -> str:
    d = json.loads(path.read_text(encoding='utf-8')) if path.exists() else {}
    before = json.dumps(d)
    wanted = [('UserPromptSubmit', COMMAND, 10)]
    memory = HOME / '.hindsight' / 'coding-agents' / 'dist'
    if memory.exists():
        wanted += [(e, f'node "{(memory / f).as_posix()}"', s) for e, f, s in (
            ('SessionStart', 'claude-sessionstart-hook.js', 30), ('UserPromptSubmit', 'claude-hook.js', 30), ('Stop', 'claude-stop-hook.js', 60))]
    hooks = d.setdefault('hooks', {})
    for event, command, seconds in wanted:
        have = any(h.get('command') == command for g in hooks.get(event, []) for h in g.get('hooks', []))
        if not remove and not have:
            hooks.setdefault(event, []).append({'hooks': [{'type': 'command', 'command': command, 'timeout': seconds}]})
    if remove:
        hooks['UserPromptSubmit'] = [g for g in hooks.get('UserPromptSubmit', []) if all(h.get('command') != COMMAND for h in g.get('hooks', []))]
    if json.dumps(d) != before:
        save(path, json.dumps(d, indent=2, ensure_ascii=False))
    return 'removed' if remove else 'connected'


def main() -> None:
    remove, hidden = '--remove' in sys.argv, private(DOCS)
    for home in [HERMES, *sorted(p.parent for p in (HERMES / 'profiles').glob('*/config.yaml'))]:
        name = 'default' if home == HERMES else home.name
        if name not in hidden:
            print(f'{name}: {hermes(home, remove)}')
    if (HOME / '.claude').exists():
        print(f'Claude Code: {claude(HOME / ".claude" / "settings.json", remove)}')


if __name__ == '__main__':
    main()
