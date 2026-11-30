import Foundation
import Darwin

struct ProcessScanner: Sendable {
    private struct RawProcess {
        let pid: Int32
        let ppid: Int32
        let cpu: Double
        let rssKB: Double
        let etime: String
        let user: String
        let commandLine: String

        var executableName: String {
            let firstToken = commandLine.split(separator: " ", maxSplits: 1).first.map(String.init) ?? commandLine
            let stripped = firstToken.hasPrefix("-") ? String(firstToken.dropFirst()) : firstToken
            return URL(fileURLWithPath: stripped).lastPathComponent
        }
    }

    private struct RawListener {
        let pid: Int32
        let command: String
        var ports: [Int]
        var addresses: [String]
    }

    private static let systemProcessNames: Set<String> = [
        "ControlCenter", "rapportd", "AirPlayXPCHelper", "mDNSResponder",
        "sharingd", "remoted", "WindowServer", "identityservicesd",
        "systemd", "launchd", "cupsd", "netbiosd", "smbd", "UserEventAgent",
        "BluetoothUIService", "WiFiAgent", "awdd", "apsd", "cloudd",
        "nsurlsessiond", "trustd", "loginwindow", "Finder", "Dock",
        "Spotify", "Dropbox", "OneDrive", "Slack", "Discord", "zoom.us",
        "Figma", "Linear", "Notion", "Raycast", "1Password", "Tailscale",
        "tailscaled", "IPNExtension", "Lookout"
    ]

    private static let systemPathPrefixes: [String] = [
        "/System/",
        "/usr/libexec/",
        "/usr/sbin/",
        "/Library/Apple/"
    ]

    private static let ignoredTaskExecutables: Set<String> = [
        "zsh", "bash", "sh", "fish", "tcsh", "csh", "dash", "login",
        "tmux", "screen", "ssh", "ssh-agent", "mosh-client",
        "git", "less", "more", "cat", "tail", "head", "grep", "rg", "fd", "fzf",
        "vim", "nvim", "vi", "nano", "emacs", "hx", "helix",
        "ps", "lsof", "top", "htop", "btop", "watch", "sleep",
        "wezterm", "wezterm-gui", "wezterm-mux-server",
        "ghostty", "iterm2", "itermserver", "terminal", "warp", "kitty", "alacritty", "hyper",
        "claude", "codex", "agy", "antigravity", "Lookout"
    ]

    private static let wrapperExecutables: Set<String> = [
        "bundle", "bundler", "npm", "pnpm", "yarn", "npx", "bunx",
        "env", "sh", "bash", "zsh", "foreman", "overmind", "mise", "asdf", "rbenv", "nodenv"
    ]

    private static let ignoredTaskSubstrings: [String] = [
        "language_server", "tsserver", "pyright", "pylance", "rust-analyzer",
        "sourcekit-lsp", "solargraph", "rubocop --lsp", "eslint_d", "prettierd",
        "gopls", "clangd", "lua-language-server", "vscode-eslint", "mcp-server",
        "wezterm", "starship", "zsh-autosuggestions", "gitstatusd"
    ]

    private static let devTaskKeywords: [String] = [
        // Ruby / Rails
        "rake", "sidekiq", "good_job", "solid_queue", "delayed_job", "resque",
        "rspec", "rails runner", "rails console", "rails db:", "rails assets:",
        "guard", "foreman", "overmind", "bin/jobs", "bin/dev",
        // JS / TS / Frontend
        "tsc", "tailwindcss", "tailwind", "jest", "vitest", "playwright", "cypress",
        "esbuild", "rollup", "webpack", "turbo ", "nx ", "nodemon", "concurrently", "bullmq",
        // Python
        "celery", "pytest", "rq worker", "dramatiq", "alembic", "manage.py",
        // Go / Rust / Build / Infra
        "cargo watch", "cargo test", "cargo build", "go test", "air", "make",
        "docker compose", "docker build", "kubectl port-forward", "terraform", "ansible"
    ]

    func scan() -> ScannerSnapshot {
        let currentUser = NSUserName()
        let listeners = fetchListeningSockets()
        let processTable = fetchProcessTable()

        let activeAgents = countActiveAgentSessions(in: processTable, currentUser: currentUser)

        // Identify portless dev tasks from the same ps snapshot
        let candidateTaskPIDs = findPortlessTaskPIDs(
            in: processTable,
            excluding: Set(listeners.keys),
            currentUser: currentUser
        )

        let allTrackedPIDs = Array(Set(listeners.keys).union(candidateTaskPIDs))
        guard !allTrackedPIDs.isEmpty else {
            return ScannerSnapshot(servers: [], activeAgents: activeAgents, scannedAt: .now)
        }

        let cwds = fetchWorkingDirectories(for: allTrackedPIDs)
        var results: [ListeningServer] = []
        results.reserveCapacity(allTrackedPIDs.count)

        // 1. Listening ports
        for (pid, listener) in listeners {
            guard let proc = processTable[pid] else { continue }

            let isSystem = detectIsSystem(proc: proc, currentUser: currentUser)
            let chain = buildAncestorChain(startingAt: pid, table: processTable)
            let (source, isOrphaned) = attributeSource(proc: proc, chain: chain, isSystem: isSystem)
            let framework = detectFramework(processName: listener.command, commandLine: proc.commandLine)
            let sortedPorts = Array(Set(listener.ports)).sorted()
            let sortedAddresses = Array(Set(listener.addresses)).sorted()

            let chainSummary = chain
                .prefix(4)
                .map { $0.executableName }
                .joined(separator: " ← ")

            results.append(ListeningServer(
                pid: pid,
                ppid: proc.ppid,
                kind: .port,
                ports: sortedPorts,
                bindAddresses: sortedAddresses,
                processName: listener.command,
                framework: framework,
                commandLine: proc.commandLine,
                workingDirectory: cwds[pid],
                cpuPercent: proc.cpu,
                memoryMB: proc.rssKB / 1024.0,
                elapsedTime: proc.etime,
                uptimeSeconds: parseElapsedSeconds(proc.etime),
                user: proc.user,
                source: source,
                isOrphaned: isOrphaned,
                isSystem: isSystem,
                parentChainSummary: chainSummary
            ))
        }

        // 2. Portless dev tasks
        for pid in candidateTaskPIDs {
            guard let proc = processTable[pid] else { continue }

            let chain = buildAncestorChain(startingAt: pid, table: processTable)
            let (source, isOrphaned) = attributeSource(proc: proc, chain: chain, isSystem: false)
            let framework = detectFramework(processName: proc.executableName, commandLine: proc.commandLine)
            let chainSummary = chain
                .prefix(4)
                .map { $0.executableName }
                .joined(separator: " ← ")

            results.append(ListeningServer(
                pid: pid,
                ppid: proc.ppid,
                kind: .task,
                ports: [],
                bindAddresses: [],
                processName: proc.executableName,
                framework: framework,
                commandLine: proc.commandLine,
                workingDirectory: cwds[pid],
                cpuPercent: proc.cpu,
                memoryMB: proc.rssKB / 1024.0,
                elapsedTime: proc.etime,
                uptimeSeconds: parseElapsedSeconds(proc.etime),
                user: proc.user,
                source: source,
                isOrphaned: isOrphaned,
                isSystem: false,
                parentChainSummary: chainSummary
            ))
        }

        results.sort { lhs, rhs in
            if lhs.kind != rhs.kind {
                return lhs.kind == .port
            }
            if lhs.source.sortPriority != rhs.source.sortPriority {
                return lhs.source.sortPriority < rhs.source.sortPriority
            }
            if lhs.primaryPort != rhs.primaryPort {
                return lhs.primaryPort < rhs.primaryPort
            }
            return lhs.uptimeSeconds > rhs.uptimeSeconds
        }

        return ScannerSnapshot(servers: results, activeAgents: activeAgents, scannedAt: .now)
    }

    @discardableResult
    static func terminate(pid: Int32, force: Bool = false) -> Bool {
        let sig = force ? SIGKILL : SIGTERM
        return Darwin.kill(pid, sig) == 0
    }

    static func isAlive(pid: Int32) -> Bool {
        Darwin.kill(pid, 0) == 0
    }

    // MARK: - Portless Task Detection

    private func findPortlessTaskPIDs(
        in table: [Int32: RawProcess],
        excluding listenerPIDs: Set<Int32>,
        currentUser: String
    ) -> [Int32] {
        var matched: Set<Int32> = []

        for (pid, proc) in table {
            guard !listenerPIDs.contains(pid),
                  proc.user == currentUser,
                  !detectIsSystem(proc: proc, currentUser: currentUser)
            else { continue }

            let exec = proc.executableName.lowercased()
            let cmd = proc.commandLine.lowercased()

            if Self.ignoredTaskExecutables.contains(exec) { continue }
            if Self.ignoredTaskSubstrings.contains(where: { cmd.contains($0) }) { continue }
            if proc.commandLine.contains(".app/Contents/") { continue }

            let chain = buildAncestorChain(startingAt: pid, table: table)
            let (source, isOrphaned) = attributeSource(proc: proc, chain: chain, isSystem: false)

            // Only track tasks tied to agents, terminals, or orphaned dev processes
            guard source.isAgent || source == .terminal || isOrphaned else { continue }

            // Skip the agent CLI binary itself (only track child processes it spawned)
            if isAgentCLIProcess(commandLine: proc.commandLine, execName: proc.executableName) {
                continue
            }

            let matchesDevKeyword = Self.devTaskKeywords.contains(where: { cmd.contains($0) })
            if matchesDevKeyword || source.isAgent {
                matched.insert(pid)
            }
        }

        // Deduplicate thin wrapper parents (e.g., `bundle exec rake` wrapping `ruby rake`,
        // or `npm run watch` wrapping `tsc --watch` or a listening server).
        let activeChildren = matched.union(listenerPIDs)
        var parentsOfActiveChildren: Set<Int32> = []
        for childPID in activeChildren {
            if let child = table[childPID] {
                parentsOfActiveChildren.insert(child.ppid)
            }
        }

        return matched.filter { pid in
            guard let proc = table[pid] else { return false }
            if parentsOfActiveChildren.contains(pid) {
                let exec = proc.executableName.lowercased()
                if Self.wrapperExecutables.contains(exec) {
                    return false
                }
            }
            return true
        }
    }

    // MARK: - Shell Probes

    private func runCommand(_ launchPath: String, arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return ""
        }

        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func fetchListeningSockets() -> [Int32: RawListener] {
        let output = runCommand("/usr/sbin/lsof", arguments: [
            "-iTCP", "-sTCP:LISTEN", "-n", "-P", "-F", "pcn"
        ])

        var map: [Int32: RawListener] = [:]
        var currentPID: Int32?
        var currentCommand = ""

        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard let prefix = rawLine.first else { continue }
            let value = String(rawLine.dropFirst())

            switch prefix {
            case "p":
                if let pid = Int32(value) {
                    currentPID = pid
                    currentCommand = ""
                }
            case "c":
                currentCommand = value
            case "n":
                guard let pid = currentPID else { continue }
                if let (addr, port) = parseSocketAddress(value) {
                    if var existing = map[pid] {
                        existing.ports.append(port)
                        existing.addresses.append(addr)
                        map[pid] = existing
                    } else {
                        map[pid] = RawListener(
                            pid: pid,
                            command: currentCommand,
                            ports: [port],
                            addresses: [addr]
                        )
                    }
                }
            default:
                break
            }
        }

        return map
    }

    private func parseSocketAddress(_ raw: String) -> (String, Int)? {
        guard let lastColon = raw.lastIndex(of: ":") else { return nil }
        let portString = String(raw[raw.index(after: lastColon)...])
        guard let port = Int(portString), port > 0 else { return nil }
        let host = String(raw[..<lastColon])
        return (host, port)
    }

    private func fetchProcessTable() -> [Int32: RawProcess] {
        let output = runCommand("/bin/ps", arguments: [
            "-ax", "-ww", "-o", "pid=,ppid=,%cpu=,rss=,etime=,user=,command="
        ])

        var table: [Int32: RawProcess] = [:]
        for line in output.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            let tokens = splitFixedFields(trimmed, count: 6)
            guard tokens.count == 7,
                  let pid = Int32(tokens[0]),
                  let ppid = Int32(tokens[1]),
                  let cpu = Double(tokens[2]),
                  let rss = Double(tokens[3])
            else { continue }

            table[pid] = RawProcess(
                pid: pid,
                ppid: ppid,
                cpu: cpu,
                rssKB: rss,
                etime: tokens[4],
                user: tokens[5],
                commandLine: tokens[6]
            )
        }
        return table
    }

    private func splitFixedFields(_ line: String, count: Int) -> [String] {
        var fields: [String] = []
        fields.reserveCapacity(count + 1)

        var idx = line.startIndex
        let end = line.endIndex

        while fields.count < count && idx < end {
            while idx < end && line[idx].isWhitespace {
                idx = line.index(after: idx)
            }
            guard idx < end else { break }
            let start = idx
            while idx < end && !line[idx].isWhitespace {
                idx = line.index(after: idx)
            }
            fields.append(String(line[start..<idx]))
        }

        while idx < end && line[idx].isWhitespace {
            idx = line.index(after: idx)
        }
        if idx < end {
            fields.append(String(line[idx..<end]))
        }
        return fields
    }

    private func fetchWorkingDirectories(for pids: [Int32]) -> [Int32: String] {
        guard !pids.isEmpty else { return [:] }
        let pidList = pids.map(String.init).joined(separator: ",")
        let output = runCommand("/usr/sbin/lsof", arguments: [
            "-a", "-d", "cwd", "-F", "pn", "-p", pidList
        ])

        var map: [Int32: String] = [:]
        var currentPID: Int32?

        for line in output.split(whereSeparator: \.isNewline) {
            guard let prefix = line.first else { continue }
            let value = String(line.dropFirst())
            if prefix == "p" {
                currentPID = Int32(value)
            } else if prefix == "n", let pid = currentPID, !value.isEmpty {
                map[pid] = value
            }
        }
        return map
    }

    // MARK: - Attribution & Classification

    private func buildAncestorChain(startingAt pid: Int32, table: [Int32: RawProcess]) -> [RawProcess] {
        var chain: [RawProcess] = []
        var visited: Set<Int32> = []
        var current = pid

        while let proc = table[current], !visited.contains(current) {
            visited.insert(current)
            chain.append(proc)
            if proc.ppid <= 1 || proc.ppid == current {
                break
            }
            current = proc.ppid
        }
        return chain
    }

    private func detectIsSystem(proc: RawProcess, currentUser: String) -> Bool {
        if proc.user != currentUser && proc.user != "root" {
            return true
        }
        if Self.systemProcessNames.contains(proc.executableName) {
            return true
        }
        for prefix in Self.systemPathPrefixes {
            if proc.commandLine.hasPrefix(prefix) {
                return true
            }
        }
        if proc.commandLine.contains("/Applications/Antigravity.app") && proc.executableName == "Antigravity" {
            return true
        }
        return false
    }

    private func attributeSource(
        proc: RawProcess,
        chain: [RawProcess],
        isSystem: Bool
    ) -> (AgentSource, Bool) {
        if isSystem {
            return (.system, false)
        }

        // First pass: check coding agents (closest ancestor wins over terminal emulator)
        for ancestor in chain {
            if let agent = matchAgentTool(commandLine: ancestor.commandLine, execName: ancestor.executableName) {
                return (agent, false)
            }
        }

        // Second pass: check common macOS terminal emulators & multiplexers
        for ancestor in chain {
            if isTerminalEmulator(commandLine: ancestor.commandLine, execName: ancestor.executableName) {
                return (.terminal, false)
            }
        }

        // Orphaned heuristic: reparented directly to launchd (ppid == 1) and looks like a user dev process
        let isOrphaned = proc.ppid == 1 && !isKnownBackgroundService(proc.commandLine, execName: proc.executableName)
        if isOrphaned {
            return (.orphaned, true)
        }

        return (.other, false)
    }

    private func matchAgentTool(commandLine: String, execName: String) -> AgentSource? {
        let lowerCmd = commandLine.lowercased()
        let lowerExec = execName.lowercased()

        if lowerCmd.contains("antigravity") || lowerCmd.contains(".gemini/antigravity") || lowerExec == "agy" {
            return .antigravity
        }

        if lowerExec == "claude"
            || lowerCmd.contains("/claude ")
            || lowerCmd.hasSuffix("/claude")
            || lowerCmd.contains("claude-code")
            || lowerCmd.contains("@anthropic-ai/claude") {
            return .claude
        }

        if lowerExec == "codex"
            || lowerCmd.contains("/codex ")
            || lowerCmd.hasSuffix("/codex")
            || lowerCmd.contains("@openai/codex") {
            return .codex
        }

        return nil
    }

    private func isAgentCLIProcess(commandLine: String, execName: String) -> Bool {
        let lowerExec = execName.lowercased()
        let lowerCmd = commandLine.lowercased()
        if lowerExec == "claude" || lowerExec == "codex" || lowerExec == "agy" || lowerExec == "antigravity" {
            return true
        }
        // Node-wrapped Claude Code or Codex CLI entrypoints
        if lowerExec == "node" && (lowerCmd.contains("@anthropic-ai/claude-code") || lowerCmd.contains("@openai/codex")) {
            return true
        }
        return false
    }

    private func isTerminalEmulator(commandLine: String, execName: String) -> Bool {
        let lowerCmd = commandLine.lowercased()
        let lowerExec = execName.lowercased()

        let terminalTokens = [
            "wezterm", "ghostty", "iterm", "terminal.app", "warp.app",
            "kitty", "alacritty", "hyper.app", "rio.app", "tabby.app"
        ]
        if terminalTokens.contains(where: { lowerCmd.contains($0) }) {
            return true
        }
        if lowerExec == "tmux" || lowerExec == "screen" || lowerExec == "terminal" {
            return true
        }
        // IDE integrated terminals (VS Code, Cursor, Zed)
        if lowerCmd.contains("visual studio code.app")
            || lowerCmd.contains("cursor.app")
            || lowerCmd.contains("zed.app") {
            return true
        }
        return false
    }

    private func isKnownBackgroundService(_ commandLine: String, execName: String) -> Bool {
        let lower = (execName + " " + commandLine).lowercased()
        let services = [
            "postgres", "redis-server", "mongod", "mysqld", "ollama",
            "docker", "orbstack", "colima", "lima", "nginx", "caddy", "mysql"
        ]
        return services.contains { lower.contains($0) }
    }

    private func countActiveAgentSessions(
        in table: [Int32: RawProcess],
        currentUser: String
    ) -> [AgentSessionCount] {
        var counts: [AgentSource: Int] = [:]

        for proc in table.values where proc.user == currentUser {
            let lowerExec = proc.executableName.lowercased()
            let lowerCmd = proc.commandLine.lowercased()

            if lowerExec == "claude" || lowerCmd.contains("@anthropic-ai/claude-code") {
                counts[.claude, default: 0] += 1
            } else if lowerExec == "codex" || lowerCmd.contains("@openai/codex") {
                counts[.codex, default: 0] += 1
            } else if lowerCmd.contains("antigravity") && lowerCmd.contains("language_server") {
                counts[.antigravity, default: 0] += 1
            }
        }

        let order: [AgentSource] = [.claude, .codex, .antigravity]
        return order.compactMap { src in
            guard let count = counts[src], count > 0 else { return nil }
            return AgentSessionCount(source: src, count: count)
        }
    }

    private func detectFramework(processName: String, commandLine: String) -> String {
        let lower = commandLine.lowercased()
        let exec = processName.lowercased()

        // Ruby / Rails tasks & servers
        if lower.contains("sidekiq") { return "Sidekiq" }
        if lower.contains("good_job") { return "GoodJob" }
        if lower.contains("solid_queue") { return "SolidQueue" }
        if lower.contains("delayed_job") { return "DelayedJob" }
        if lower.contains("rspec") { return "RSpec" }
        if lower.contains("rake") { return "Rake" }
        if lower.contains("rails") || lower.contains("puma") { return "Rails" }

        // JS / TS
        if lower.contains("next-server") || lower.contains("next dev") || lower.contains("/next ") {
            return "Next.js"
        }
        if lower.contains("vite") { return "Vite" }
        if lower.contains("vitest") { return "Vitest" }
        if lower.contains("jest") { return "Jest" }
        if lower.contains("playwright") { return "Playwright" }
        if lower.contains("cypress") { return "Cypress" }
        if lower.contains("tailwind") { return "Tailwind" }
        if lower.contains("tsc") { return "TypeScript" }
        if lower.contains("astro") { return "Astro" }
        if lower.contains("nuxt") { return "Nuxt" }
        if lower.contains("remix") { return "Remix" }
        if lower.contains("svelte") { return "SvelteKit" }
        if lower.contains("storybook") { return "Storybook" }
        if lower.contains("webpack") { return "Webpack" }
        if lower.contains("esbuild") { return "esbuild" }
        if lower.contains("tsx") { return "TSX" }

        // Python
        if lower.contains("celery") { return "Celery" }
        if lower.contains("pytest") { return "Pytest" }
        if lower.contains("uvicorn") { return "Uvicorn" }
        if lower.contains("gunicorn") { return "Gunicorn" }
        if lower.contains("fastapi") { return "FastAPI" }
        if lower.contains("flask") { return "Flask" }
        if lower.contains("manage.py") || lower.contains("django") { return "Django" }
        if lower.contains("streamlit") { return "Streamlit" }
        if lower.contains("jupyter") { return "Jupyter" }

        // Infra / DB / Build
        if lower.contains("postgres") { return "PostgreSQL" }
        if lower.contains("redis-server") { return "Redis" }
        if lower.contains("mongod") { return "MongoDB" }
        if lower.contains("ollama") { return "Ollama" }
        if lower.contains("ngrok") || lower.contains("cloudflared") { return "Tunnel" }
        if lower.contains("docker") || lower.contains("orbstack") { return "Docker" }
        if lower.contains("caddy") { return "Caddy" }
        if lower.contains("nginx") { return "Nginx" }
        if lower.contains("cargo") { return "Cargo" }
        if lower.contains("terraform") { return "Terraform" }

        switch exec {
        case "node": return "Node.js"
        case "bun": return "Bun"
        case "deno": return "Deno"
        case "python", "python3": return "Python"
        case "ruby": return "Ruby"
        case "go": return "Go"
        case "cargo": return "Rust"
        case "java": return "Java"
        case "php": return "PHP"
        case "make": return "Make"
        default: return processName
        }
    }

    private func parseElapsedSeconds(_ etime: String) -> Int {
        var days = 0
        var timePart = etime
        if let dash = etime.firstIndex(of: "-") {
            days = Int(etime[..<dash]) ?? 0
            timePart = String(etime[etime.index(after: dash)...])
        }

        let parts = timePart.split(separator: ":").compactMap { Int($0) }
        switch parts.count {
        case 2:
            return days * 86400 + parts[0] * 60 + parts[1]
        case 3:
            return days * 86400 + parts[0] * 3600 + parts[1] * 60 + parts[2]
        default:
            return 0
        }
    }
}
