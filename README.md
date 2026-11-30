# Lookout

A featherweight native macOS menu bar utility that shows what your AI coding agents (Claude, Codex, Antigravity) and terminal sessions have left running—both listening ports and portless background tasks.

**Overview & screenshots:** [naveed.io/lookout](https://naveed.io/lookout)

## Download

Grab the latest Apple Silicon build directly from GitHub Releases:

1. Download [**Lookout.dmg**](https://github.com/naveedkakal/lookout/releases/download/latest/Lookout.dmg) and drag `Lookout.app` into **Applications**.
2. Because this build is not Apple-notarized, clear macOS quarantine once before opening:
   ```bash
   xattr -cr /Applications/Lookout.app
   ```

## Features

- **Agent & Project Attribution** — Walks each process's ancestor tree and working directory (`cwd`) so you see `my-app · Next.js · Claude` instead of `node (PID 48219)`.
- **Clickable Session Filters** — Click active agent chips (`Claude`, `Codex`, `Antigravity`) to filter down to a specific agent's ports and tasks.
- **Ports & Portless Tasks** — Tracks listening TCP ports (`Next.js`, `Vite`, `Rails`, `Uvicorn`, `Docker`, etc.) alongside portless dev workers and runners (`rake`, `sidekiq`, `rspec`, `tsc`, `tailwind`, `pytest`, `cargo`, and long-running agent jobs).
- **Orphan & Stalled Detection** — Highlights servers whose parent agent/shell already exited and tasks sitting idle for >15m, with one-click **Stop**, **Force Kill**, and **Kill All Orphans**.
- **Low Overhead** — Native Swift 6 + SwiftUI (`~25 MB` RAM, zero dependencies). Polls every `2.5s` only while the popover is open, dropping to `30s` (or `Off`) in the background.
- **Launch at Login** — Native `SMAppService` toggle built into Preferences.

## Build & Run Locally

Requires macOS 14+ and Swift 6 (Xcode Command Line Tools).

```bash
# Build dist/Lookout.app
./build.sh

# Build and launch immediately
./build.sh --run

# Build and install to /Applications/Lookout.app
./build.sh --install

# Build dist/Lookout.dmg
./build.sh --dmg
```

## License

MIT
