import Foundation
import SwiftUI

enum AgentSource: String, CaseIterable, Identifiable, Sendable, Hashable {
    case claude = "Claude"
    case codex = "Codex"
    case antigravity = "Antigravity"
    case terminal = "Terminal"
    case orphaned = "Orphaned"
    case other = "Local"
    case system = "System"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .claude: return "sparkle"
        case .codex: return "chevron.left.forwardslash.chevron.right"
        case .antigravity: return "atom"
        case .terminal: return "terminal.fill"
        case .orphaned: return "exclamationmark.triangle.fill"
        case .other: return "cpu"
        case .system: return "gearshape.fill"
        }
    }

    var accentColor: Color {
        switch self {
        case .claude: return Color(red: 0.93, green: 0.56, blue: 0.36)      // warm coral/terracotta
        case .codex: return Color(red: 0.32, green: 0.82, blue: 0.65)       // emerald mint
        case .antigravity: return Color(red: 0.45, green: 0.62, blue: 1.0)  // electric cobalt
        case .terminal: return Color(red: 0.72, green: 0.54, blue: 0.98)     // soft violet
        case .orphaned: return Color(red: 0.98, green: 0.72, blue: 0.24)    // amber warning
        case .other: return Color(red: 0.58, green: 0.65, blue: 0.74)       // cool slate
        case .system: return Color.secondary
        }
    }

    var isAgent: Bool {
        switch self {
        case .claude, .codex, .antigravity: return true
        default: return false
        }
    }

    var sortPriority: Int {
        switch self {
        case .orphaned: return 0
        case .claude: return 1
        case .codex: return 2
        case .antigravity: return 3
        case .terminal: return 4
        case .other: return 5
        case .system: return 6
        }
    }
}

enum ProcessKind: String, Sendable, Hashable {
    case port
    case task
}

struct ListeningServer: Identifiable, Sendable, Hashable {
    let pid: Int32
    let ppid: Int32
    let kind: ProcessKind
    let ports: [Int]
    let bindAddresses: [String]
    let processName: String
    let framework: String
    let commandLine: String
    let workingDirectory: String?
    let cpuPercent: Double
    let memoryMB: Double
    let elapsedTime: String
    let uptimeSeconds: Int
    let user: String
    let source: AgentSource
    let isOrphaned: Bool
    let isSystem: Bool
    let parentChainSummary: String

    var id: String { "\(pid)" }

    var isTask: Bool { kind == .task }

    var primaryPort: Int {
        ports.first ?? 0
    }

    var projectName: String {
        guard let cwd = workingDirectory, !cwd.isEmpty else {
            return processName
        }
        let trimmed = cwd.hasSuffix("/") && cwd.count > 1 ? String(cwd.dropLast()) : cwd
        if trimmed == NSHomeDirectory() {
            return "~"
        }
        return URL(fileURLWithPath: trimmed).lastPathComponent
    }

    var displayPath: String? {
        guard let cwd = workingDirectory, !cwd.isEmpty else { return nil }
        let home = NSHomeDirectory()
        if cwd == home { return "~" }
        if cwd.hasPrefix(home + "/") {
            return "~" + String(cwd.dropFirst(home.count))
        }
        return cwd
    }

    var localhostURL: URL? {
        guard primaryPort > 0 else { return nil }
        return URL(string: "http://localhost:\(primaryPort)")
    }

    var isBusy: Bool {
        cpuPercent >= 25.0 || memoryMB >= 1024.0
    }

    var isStale: Bool {
        if isTask {
            // Portless task running >15m with near-zero CPU is likely stalled
            return uptimeSeconds >= 15 * 60 && cpuPercent < 0.2
        }
        // Listening server older than 6 hours and barely using CPU
        return uptimeSeconds >= 6 * 3600 && cpuPercent < 0.5
    }

    var formattedUptime: String {
        if uptimeSeconds < 60 {
            return "\(max(1, uptimeSeconds))s"
        } else if uptimeSeconds < 3600 {
            return "\(uptimeSeconds / 60)m"
        } else if uptimeSeconds < 86400 {
            let h = uptimeSeconds / 3600
            let m = (uptimeSeconds % 3600) / 60
            return m > 0 ? "\(h)h \(m)m" : "\(h)h"
        } else {
            let d = uptimeSeconds / 86400
            let h = (uptimeSeconds % 86400) / 3600
            return h > 0 ? "\(d)d \(h)h" : "\(d)d"
        }
    }

    var formattedMemory: String {
        if memoryMB >= 1024 {
            return String(format: "%.1f GB", memoryMB / 1024.0)
        }
        return String(format: "%.0f MB", memoryMB)
    }

    var formattedCPU: String {
        if cpuPercent < 0.1 {
            return "0%"
        } else if cpuPercent < 10 {
            return String(format: "%.1f%%", cpuPercent)
        }
        return String(format: "%.0f%%", cpuPercent)
    }
}

struct AgentSessionCount: Identifiable, Sendable, Hashable {
    let source: AgentSource
    let count: Int
    var id: AgentSource { source }
}

struct ScannerSnapshot: Sendable {
    let servers: [ListeningServer]
    let activeAgents: [AgentSessionCount]
    let scannedAt: Date

    static let empty = ScannerSnapshot(servers: [], activeAgents: [], scannedAt: .now)
}

enum ServerFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case ports = "Ports"
    case tasks = "Tasks"
    case agents = "Agents"
    case orphans = "Orphans"

    var id: String { rawValue }
}

enum BackgroundPollInterval: Int, CaseIterable, Identifiable {
    case fifteen = 15
    case thirty = 30
    case sixty = 60
    case manual = 0

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .fifteen: return "15s"
        case .thirty: return "30s"
        case .sixty: return "60s"
        case .manual: return "Off"
        }
    }
}
