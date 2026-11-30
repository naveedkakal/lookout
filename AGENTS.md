# AGENTS.md

Guidance for coding agents (Claude, Codex, Antigravity) working on **Lookout**.

## Intent & Goals

**Lookout** is a lightweight, native macOS menu bar utility for developers running multiple AI coding agents and terminal sessions in parallel. Its job is to answer one question at a glance: *"What servers and background dev tasks did my agents or terminal leave running on my Mac?"*

### Core Principles
- **Featherweight first:** Pure Swift 6 + SwiftUI with zero third-party dependencies and no Electron/background daemons. Keep idle CPU near `0%` and RAM low (`~25 MB`). Polling must remain adaptive: fast (`2.5s`) only while the menu bar popover is open, slow (`15s`/`30s`/`60s`/`Off`) when closed.
- **High signal, low noise:** Default to showing developer-relevant listening ports and portless dev tasks (e.g., `rake`, `sidekiq`, `rspec`, `tsc`, `tailwind`, `pytest`, `cargo`, long-running agent commands). Hide macOS system daemons unless explicitly toggled on, and deduplicate thin wrapper parents (`bundle`, `npm`, `pnpm`, `sh`).
- **Context over raw PIDs:** Always prefer showing *project folder* (via `cwd`), *framework/runtime*, and *attribution* (**Claude**, **Codex**, **Antigravity**, **Terminal**, **Orphaned**) over raw process names.
- **Native macOS polish:** Translucent `.ultraThinMaterial` popover, clean SF Symbols (`scope` / `dot.scope`), crisp monospace port/task badges, fast hover actions, and an expandable inspector drawer.
- **Direct distribution:** Distributed free via GitHub Releases (`naveedkakal/lookout`) and showcased at `naveed.io/lookout` (not Mac App Store, since App Sandbox blocks cross-process `lsof`/`ps`/`kill`).

## Architecture

No Xcode project—built directly with SwiftPM and packaged into a standalone `.app` bundle via `build.sh`.

- `Package.swift` — Swift 6.0 package targeting macOS 14+.
- `Sources/Lookout/LookoutApp.swift` — `@main` entry point using `MenuBarExtra` (`.window` style) with live count and warning icon (`scope` / `dot.scope`).
- `Sources/Lookout/Models.swift` — `AgentSource`, `ProcessKind` (`.port` / `.task`), `ListeningServer`, `AgentSessionCount`, `ScannerSnapshot`, `ServerFilter`, `BackgroundPollInterval`.
- `Sources/Lookout/ProcessScanner.swift` — Off-main-thread scanner combining `lsof -iTCP -sTCP:LISTEN -n -P -F pcn`, `ps -ax -ww`, and `lsof -a -d cwd -F pn` to attribute processes via ancestor chain, detect portless dev tasks, infer frameworks, and send `SIGTERM`/`SIGKILL`.
- `Sources/Lookout/ServerMonitor.swift` — `@MainActor @Observable` store managing adaptive polling, filtering/search, toast feedback, kill actions, and native Launch at Login (`SMAppService.mainApp`).
- `Sources/Lookout/PopoverView.swift` — Main translucent popover: header summary, active agent sessions strip, filter pills (`All`, `Ports`, `Tasks`, `Agents`, `Orphans`), search bar, server/task list, preferences drawer, and footer.
- `Sources/Lookout/ServerRowView.swift` — Individual card with `:port` or dashed `TASK` badge, source pill, `Idle`/`Stalled?` flags, hover quick-actions, and expandable process inspector.
- `build.sh` — Compiles release binary (`swift build -c release --disable-sandbox`), writes `Info.plist` (`LSUIElement = true`), packages `dist/Lookout.app`, and ad-hoc signs it.

## Common Commands

```bash
# Build dist/Lookout.app
./build.sh

# Rebuild and relaunch immediately
./build.sh --run

# Build and install to /Applications/Lookout.app (required for Launch at Login)
./build.sh --install

# Package release zip in dist/
./build.sh --release
```

## Notes for Future Changes

- Maintain Swift 6 strict concurrency (`Sendable` data models, scanning on `Task.detached(priority: .utility)`, UI state on `@MainActor`).
- Keep `ProcessScanner` fast: avoid spawning per-PID shell commands (batch `cwd` lookups in a single `lsof -p pid1,pid2,...` call).
- When adding new agent/terminal detectors, keep coding agents (`Claude`, `Codex`, `Antigravity`) higher priority than terminal emulators (`Terminal`) during ancestor-chain attribution.
- For public releases, extend `build.sh` with Developer ID `codesign` (hardened runtime) + `xcrun notarytool` notarization using the Apple Developer account.
