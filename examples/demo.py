#!/usr/bin/env python3
"""Create a demo workspace with made-up data, so you can look around BuilderOS before using your own.

    python3 examples/demo.py            # writes ./workspace
    python3 examples/demo.py my-folder

Dates are set around today. Standard library only. It never writes into a folder that isn't empty.
"""
from datetime import datetime, timedelta
import json
from pathlib import Path
import sys

NOW = datetime.now().astimezone().replace(microsecond=0)
ORG = """# Org

## Departments

| Department | Agent | Machine | Owns | Workspace |
|---|---|---|---|---|
| **Engineering** | Atlas | MacBook | Apps and infrastructure | `~/code` |
| **Engineering** | Forge | MacBook | Backend and tests | `~/code/api` |
| **Research** | Scout | MacBook | Reading, comparing, summarising | `~/research` |
| **Content** | Quill | MacBook | Blog, docs and newsletter | `~/content` |
| **Content** | Reel | MacBook | Short videos | `~/videos` |
| **Operations** | Tidy | MacBook | Backups, updates and clean-up | `~/ops` |

**Coordinator:** Atlas
**Owner:** Alex
"""
PROJECTS = {
    'weather-app': ('Weather App', 'Engineering', 'Beta is out to 20 testers', 'Fix the offline cache'),
    'api': ('Public API', 'Engineering', 'Version 1 is live', 'Add rate limits'),
    'market-research': ('Market Research', 'Research', 'Five competitors compared', 'Interview three users'),
    'blog': ('Blog', 'Content', 'Two posts a month', 'Publish the launch post'),
    'launch-video': ('Launch Video', 'Content', 'Script approved', 'Record the screen demo'),
    'home-server': ('Home Server', 'Operations', 'Running', 'Test a full restore'),
}
GOALS = [('aa01', 'Launch Weather App 1.0', 'engineering', 21), ('aa02', 'Know our first 100 users', 'research', 40),
         ('aa03', 'Publish every two weeks', 'content', 30), ('aa04', 'Never lose data', 'operations', 14)]
# id, title, status, department, project, owner, goal, due in days, updated hours ago, notes
TASKS = [
    ('0001', 'Fix the offline cache', 'doing', 'engineering', 'weather-app', 'atlas', 'aa01', 2, 1, 'Reproduced it. The cache key ignores the city.'),
    ('0002', 'Add rate limits to the API', 'doing', 'engineering', 'api', 'forge', 'aa01', 6, 2, 'Limits work locally. Writing tests.'),
    ('0003', 'Choose a pricing model', 'blocked', 'research', 'market-research', 'scout', 'aa02', None, 3, 'Compared five apps. Should we start free with a paid tier, or charge once?'),
    ('0004', 'Write the launch post', 'doing', 'content', 'blog', 'quill', 'aa03', 1, 2, 'First draft is ready.'),
    ('0005', 'Record the screen demo', 'todo', 'content', 'launch-video', 'alex', 'aa01', 1, 20, ''),
    ('0006', 'Cut the 30-second version', 'todo', 'content', 'launch-video', 'reel', 'aa03', 7, 22, ''),
    ('0007', 'Test a full restore', 'todo', 'operations', 'home-server', 'tidy', 'aa04', 5, 26, ''),
    ('0008', 'Interview three users', 'todo', 'research', 'market-research', 'alex', 'aa02', 8, 30, ''),
    ('0009', 'Move backups to the new disk', 'done', 'operations', 'home-server', 'tidy', 'aa04', None, 4, 'Moved 412 GB and checked every file.'),
    ('0010', 'Compare five weather apps', 'done', 'research', 'market-research', 'scout', 'aa02', None, 5, 'Nobody shows how sure the forecast is. That is our gap.'),
    ('0011', 'Add dark mode', 'done', 'engineering', 'weather-app', 'atlas', 'aa01', None, 27, 'Follows the system setting.'),
    ('0012', 'Write the video script', 'done', 'content', 'launch-video', 'reel', 'aa03', None, 29, '30 seconds, three scenes.'),
    ('0013', 'Document the API', 'done', 'engineering', 'api', 'forge', 'aa01', None, 50, 'Every endpoint has an example.'),
]


def main() -> None:
    root = Path(sys.argv[1] if len(sys.argv) > 1 else 'workspace')
    if root.exists() and any(root.iterdir()):
        sys.exit(f'{root} is not empty; nothing was written')
    for d in ('Projects', 'Goals', 'Tasks', 'Live', 'Activity'):
        (root / d).mkdir(parents=True, exist_ok=True)
    (root / 'ORG.md').write_text(ORG, encoding='utf-8')
    for name, (title, dept, status, step) in PROJECTS.items():
        (root / f'Projects/{name}.md').write_text(f'# {title}\n\n**Path:** `~/code/{name}`\n**Department:** {dept}\n**Status:** {status}\n**Next step:** {step}\n\n- Last activity: {NOW.date()}\n', encoding='utf-8')
    for gid, title, dept, days in GOALS:
        (root / f'Goals/g-20270101-{gid}.md').write_text(f"---\ntitle: {title}\nstatus: active\ndepartment: {dept}\ntarget: '{NOW.date() + timedelta(days=days)}'\n---\n", encoding='utf-8')
    for tid, title, status, dept, project, owner, goal, due, ago, note in TASKS:
        at = (NOW - timedelta(hours=ago)).isoformat()
        lines = [f'title: {title}', f'status: {status}', f'department: {dept}', f'project: {project}', f'owner: {owner}', f'goal: g-20270101-{goal}', f"updated: '{at}'", f'updated_by: {owner}']
        lines += [f"due: '{NOW.date() + timedelta(days=due)}'"] if due is not None else []
        lines += [f"done: '{at}'"] if status == 'done' else []
        (root / f'Tasks/t-20270101-{tid}.md').write_text('---\n' + '\n'.join(lines) + '\n---\n' + (f'{at[:10]}: {note}\n' if note else ''), encoding='utf-8')
    day = {'project': 'weather-app', 'day': str(NOW.date()), 'count': 6, 'last': (NOW - timedelta(minutes=50)).isoformat(), 'subjects': ['key the cache by city', 'show when a forecast is old', 'add cache tests']}
    (root / 'Activity/commits.json').write_text(json.dumps({'days': [day]}, indent=1), encoding='utf-8')
    # Real reports expire after three minutes. These are dated a day ahead so the demo keeps glowing.
    ahead, since = int(NOW.timestamp()) + 86_400, int(NOW.timestamp()) - 1500
    busy = {'atlas': 'weather-app', 'forge': 'api', 'quill': 'blog'}
    sessions = [{'agent': a, 'project': busy.get(a), 'state': 'working' if a in busy else 'waiting' if a == 'scout' else 'ready', 'permanent': True, 'app': 'hermes', 'since': since if a in busy else None}
                for a in ('atlas', 'forge', 'scout', 'quill', 'reel', 'tidy')]
    (root / 'Live/mac.json').write_text(json.dumps({'machine': 'mac', 'at': ahead, 'sessions': sessions}, indent=1), encoding='utf-8')
    (root / 'Live/health.json').write_text(json.dumps({'at': ahead, 'level': 'ok', 'issues': []}, indent=1), encoding='utf-8')
    print(f'Demo workspace written to {root}/')


if __name__ == '__main__':
    main()
