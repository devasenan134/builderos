"""BuilderOS server: the API the Mac and Android apps talk to.

Reads and writes the Markdown files in BUILDEROS_ROOT (your
workspace folder). It listens on localhost only; Cloudflare Tunnel + Access is the way in.
With BUILDEROS_REQUIRE_ACCESS=1, any request that didn't come through Access
(no Cf-Access-Jwt-Assertion header) is refused.
"""
from __future__ import annotations

import json
import os
from pathlib import Path

from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse
from pydantic import BaseModel

from .store import Invalid, NotFound, Store

ROOT = Path(os.environ.get('BUILDEROS_ROOT') or os.environ.get('HQ_ROOT') or Path.home() / 'Documents' / 'Hermes')
DOWNLOADS = Path(os.environ.get('BUILDEROS_DOWNLOADS', '/downloads'))
REQUIRE_ACCESS = os.environ.get('BUILDEROS_REQUIRE_ACCESS') == '1'
store = Store(ROOT)
app = FastAPI(title='BuilderOS', docs_url=None, redoc_url=None)


@app.middleware('http')
async def require_access(request: Request, call_next):
    if REQUIRE_ACCESS and request.url.path != '/api/health' and 'cf-access-jwt-assertion' not in request.headers:
        return JSONResponse({'detail': 'sign in through Cloudflare Access'}, status_code=403)
    return await call_next(request)


class TaskIn(BaseModel):
    title: str | None = None
    status: str | None = None
    department: str | None = None
    project: str | None = None
    owner: str | None = None
    goal: str | None = None
    due: str | None = None
    snoozed: str | None = None
    notes: str | None = None


class GoalIn(BaseModel):
    title: str | None = None
    status: str | None = None
    department: str | None = None
    target: str | None = None
    notes: str | None = None


def _run(fn, *args):
    try:
        return fn(*args)
    except NotFound as e:
        raise HTTPException(404, f'not found: {e}') from None
    except Invalid as e:
        raise HTTPException(422, str(e)) from None


@app.get('/api/health')
def health():
    return {'ok': True, 'root_exists': ROOT.exists(), 'org': (ROOT / 'ORG.md').exists()}


@app.get('/api/state')
def state():
    """Everything a client needs in one call. Files are small, so read fresh every time."""
    return {**store.org(), 'projects': store.projects(), 'goals': store.goals(), 'tasks': store.tasks(), 'needs': store.needs(),
            'activity': store.activity()}


@app.get('/api/live')
def live():
    """Small and cheap, so clients can ask every few seconds."""
    return store.live()


@app.get('/api/needs')
def needs():
    """What waits for the owner. The phone asks for this in the background."""
    return store.needs()


class Reply(BaseModel):
    text: str


@app.post('/api/tasks/{task_id}/reply')
def reply(task_id: str, body: Reply):
    return _run(store.reply, task_id, body.text)


@app.post('/api/tasks', status_code=201)
def create_task(body: TaskIn):
    return _run(store.create, 't', body.model_dump(exclude_unset=True))


@app.patch('/api/tasks/{task_id}')
def update_task(task_id: str, body: TaskIn):
    return _run(store.update, 't', task_id, body.model_dump(exclude_unset=True))


@app.delete('/api/tasks/{task_id}', status_code=204)
def archive_task(task_id: str):
    _run(store.archive, 't', task_id)


@app.post('/api/goals', status_code=201)
def create_goal(body: GoalIn):
    return _run(store.create, 'g', body.model_dump(exclude_unset=True))


@app.patch('/api/goals/{goal_id}')
def update_goal(goal_id: str, body: GoalIn):
    return _run(store.update, 'g', goal_id, body.model_dump(exclude_unset=True))


@app.delete('/api/goals/{goal_id}', status_code=204)
def archive_goal(goal_id: str):
    _run(store.archive, 'g', goal_id)


# ---------- app downloads ----------
# DOWNLOADS/releases.json:
#   {"android": {"version": "0.1.0", "code": 1, "file": "BuilderOS-0.1.0.apk", "sha256": "..."},
#    "macos":   {"version": "0.1.0", "file": "BuilderOS-0.1.0-mac.zip", "sha256": "..."}}

def _releases() -> dict:
    try:
        return json.loads((DOWNLOADS / 'releases.json').read_text())
    except (OSError, ValueError):
        return {}


@app.get('/api/releases')
def releases():
    return _releases()


@app.get('/download/{platform}')
def download(platform: str):
    rel = _releases().get(platform)
    if not rel or '/' in rel.get('file', '/'):
        raise HTTPException(404, f'no {platform} build published')
    path = DOWNLOADS / rel['file']
    if not path.is_file():
        raise HTTPException(404, 'build file missing')
    media = 'application/vnd.android.package-archive' if platform == 'android' else 'application/zip'
    return FileResponse(path, media_type=media, filename=rel['file'])


@app.get('/', response_class=HTMLResponse)
def index():
    rel = _releases()
    rows = ''.join(
        f'<a class="dl" href="/download/{p}"><b>{label}</b><span>v{rel[p]["version"]}</span></a>'
        for p, label in (('macos', 'Mac app'), ('android', 'Android app')) if p in rel)
    return f"""<!doctype html><meta name=viewport content="width=device-width,initial-scale=1"><title>BuilderOS</title>
<style>body{{margin:0;min-height:100vh;display:grid;place-items:center;background:#0e1014;color:#e8eaee;
font:15px -apple-system,Inter,system-ui,sans-serif}}main{{width:min(420px,90vw)}}h1{{font-weight:300;font-size:34px;margin:0 0 6px}}
p{{color:#8b919c;margin:0 0 24px}}.dl{{display:flex;justify-content:space-between;padding:16px 18px;margin-bottom:10px;
border-radius:16px;background:#171a20;border:1px solid #262a33;color:inherit;text-decoration:none}}.dl:hover{{border-color:#3a4050}}
.dl span{{color:#8b919c}}</style><main><h1>BuilderOS</h1><p>Departments, goals and tasks for your agents.</p>
{rows or '<p>No builds published yet.</p>'}</main>"""
