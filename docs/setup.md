# Setup guide

Start with the [demo](../README.md#try-the-demo). This page covers your own workspace, live status, the phone and access from outside.

## Your own workspace

1. Create the folder described in the [workspace guide](workspace.md).
2. Copy `.env.example` to `.env`, then set `BUILDEROS_WORKSPACE` to that folder and `TZ` to your time zone, such as `America/Toronto`.
3. Run `docker compose up -d --build`.

On Linux the server runs as user 1000, which needs write access to the folder.

## Run without Docker

```sh
cd server
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
BUILDEROS_ROOT=../workspace .venv/bin/uvicorn app.main:app --port 8160
```

This needs Python 3.10 or later.

## Live status

The reporter looks at which agents are running on your Mac and writes `Live/mac.json`. It records the agent, the project and the start time, never messages.

```sh
BUILDEROS_ROOT=/path/to/workspace reporter/install-mac.sh
```

It runs in the background and starts again at login. If your workspace is in Documents and nothing
appears, macOS may be blocking the built-in Python. Install another one and name it with
`BUILDEROS_PYTHON=/path/to/python3`.

**Team brief.** To tell each agent what the others are doing, run this once after the reporter is installed:

```sh
/usr/bin/python3 "$HOME/Library/Application Support/BuilderOS/connect.py"
```

It adds a hook to Claude Code and to every Hermes profile, and keeps a backup of each file it changes
(`.bak-builderos`). If Hindsight's Claude Code hooks are installed, it connects those too.
Run it again with `--remove` to take the brief out.

Windows support is experimental; see `reporter/install-windows.ps1`.

## Reach it from outside

The server has no login of its own. The safe way to reach it from your phone is a tunnel with a login in front:

1. Create a Cloudflare Tunnel that sends a hostname of yours to `http://localhost:8160`.
2. Protect that hostname with Cloudflare Access, and create a service token for the apps.
3. Set `BUILDEROS_REQUIRE_ACCESS=1` in `.env` and start the server again. It then refuses requests that didn't come through Access.
4. Enter the address, client ID and client secret in each app's **Settings**.

`BUILDEROS_REQUIRE_ACCESS` only checks that Access handled the request; it doesn't verify the
token's signature. Keep port 8160 closed to everyone else.

## Android app

Download the `.apk` from the [latest release](https://github.com/devasenan134/builderos/releases/latest) on your phone and open it.
Android asks you to allow installs from your browser. In **Settings**, enter your server's `https` address. Plain `http` isn't allowed in the released app.

## Keep several machines in sync

`docker compose --profile sync up -d --build` also starts [Syncthing](https://syncthing.net) on the server, so agents on
different machines can share one workspace. Sync only the workspace, never your agents' own folders: those hold keys and chats.
