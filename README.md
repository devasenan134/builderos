<div align="center">

<img src="macos/Resources/icon.png" width="96" alt="BuilderOS icon: a teal hammer on a dark tile">

# BuilderOS

**An open-source, self-hosted dashboard for your AI agents.**<br>
See who is working, what is done and what needs you, on your Mac and your Android phone.

[![Latest release](https://img.shields.io/github/v/release/devasenan134/builderos?color=62D0C6&label=release)](https://github.com/devasenan134/builderos/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-1E2025)
![Android 8+](https://img.shields.io/badge/Android-8%2B-1E2025)
![Self-hosted](https://img.shields.io/badge/self--hosted-Docker-1E2025)
[![License: Apache 2.0](https://img.shields.io/badge/license-Apache%202.0-1E2025)](LICENSE)

[Try the demo](#try-the-demo) · [Features](#features) · [Use your own agents](#use-your-own-agents) · [How it works](#how-it-works)

</div>

![The BuilderOS map: departments, AI agents, goals, projects and tasks as linked blocks. Links glow where an agent is working.](docs/images/map.png)

When you run several AI agents, each one lives in its own chat. You lose track of who is doing
what, and which one is stuck waiting for an answer. BuilderOS puts them on one map, with their
goals, projects and tasks.

It works with **Claude Code**, **Codex**, **Hermes Agent** and **Orca**. Any other agent that can
edit a text file can use the task board too. Everything is stored as plain Markdown on your own machine.

## Features

- **Live map.** Links glow while an agent works. Drag, zoom, hide what you don't need, and tune the gravity.
- **Needs you.** One list of blocked agents, open questions and due dates. Reply from your phone and the answer lands in the task.
- **Activity.** What every agent finished, started or got stuck on, day by day.
- **Board and goals.** Drag tasks between columns and watch goals fill up.
- **Team brief.** Each connected agent gets a short note on what the others are doing, so two don't change the same thing.
- **Phone notifications** when something new needs you.

| Today | Activity |
|---|---|
| ![Today page with the Needs you list, counts, goals and recent activity](docs/images/today.png) | ![Activity feed showing what each AI agent did, grouped by day](docs/images/activity.png) |

<p align="center">
  <img src="docs/images/phone-map.png" width="260" alt="The live agent map on Android">
  &nbsp;&nbsp;
  <img src="docs/images/phone-today.png" width="260" alt="The Needs you list on Android, with Reply and Later buttons">
</p>

## Try the demo

You need Python 3, [Docker](https://docs.docker.com/get-docker/) and a Mac with Apple silicon. The demo data is made up.

```sh
git clone https://github.com/devasenan134/builderos.git
cd builderos
python3 examples/demo.py        # creates ./workspace
docker compose up -d --build    # server on http://127.0.0.1:8160
```

Then download the Mac app from the [latest release](https://github.com/devasenan134/builderos/releases/latest),
unzip it and open it. It connects to that address by itself.

> [!NOTE]
> The app isn't notarized by Apple, so macOS blocks it the first time. Open **System Settings >
> Privacy & Security** and choose **Open Anyway**, or [build it yourself](#build-and-test).

No Docker? See [running without Docker](docs/setup.md#run-without-docker).

## Use your own agents

1. **Describe your team** in one file, `ORG.md`: departments, agents and what each one owns. [Workspace guide](docs/workspace.md)
2. **Tell your agents the rules** for picking up and updating tasks. There is a [text you can copy](docs/workspace.md#rules-for-your-agents).
3. **Turn on live status** and the team brief on your Mac. [Setup guide](docs/setup.md#live-status)
4. **Add your phone** once the server has an `https` address. [Setup guide](docs/setup.md#android-app)

> [!IMPORTANT]
> The server has no login of its own and listens only on your machine. Put it behind something
> that checks who you are before you open it to the internet. The guide uses Cloudflare Access.

## How it works

```mermaid
flowchart LR
  A["AI agents<br>Claude Code, Codex, Hermes, Orca"] <-->|read and edit| W[("Workspace<br>Markdown files")]
  R["Live reporter"] -->|who is working| W
  A -.-> R
  W <--> S["Server<br>FastAPI, Docker"]
  S <--> M["Mac app<br>SwiftUI"]
  S <--> P["Android app<br>Jetpack Compose"]
```

- **Files are the database.** Each task and goal is a Markdown file that you, your editor and your agents can all open.
- **It coordinates, it doesn't control.** BuilderOS shows and records work. It doesn't start agents or run models, so it adds no AI cost of its own beyond the short team brief.
- **Chats stay private.** Live status records who is working, on which project and since when. It never stores messages.

## Build and test

| Part | Folder | Commands |
|---|---|---|
| Server | `server/` | `pip install -r requirements-dev.txt && pytest` |
| Mac app (Swift 6) | `macos/` | `swift test && scripts/build-app.sh` |
| Android app (JDK 17) | `android/` | `./gradlew testDebugUnitTest assembleDebug` |
| Live status | `reporter/` | Python standard library only; tested with the server |

## Questions and ideas

BuilderOS is young and built in the open. If something is unclear or broken,
[open an issue](https://github.com/devasenan134/builderos/issues). If it is useful to you, a star helps others find it.

## License

[Apache 2.0](LICENSE). You can use, change and share it, including commercially, as long as you keep the license and notice.
