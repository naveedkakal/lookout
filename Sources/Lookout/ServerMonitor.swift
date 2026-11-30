import Foundation
import Observation
import ServiceManagement
import AppKit

@MainActor
@Observable
final class ServerMonitor {
    var snapshot: ScannerSnapshot = .empty
    var selectedFilter: ServerFilter = .all
    var selectedAgent: AgentSource? = nil
    var searchText: String = ""
    var showSystemProcesses: Bool = false
    var expandedPID: Int32? = nil
    var isScanning: Bool = false
    var isPopoverOpen: Bool = false {
        didSet {
            if isPopoverOpen != oldValue {
                restartPollingLoop()
                if isPopoverOpen {
                    Task { await refreshNow() }
                }
            }
        }
    }

    var backgroundInterval: BackgroundPollInterval {
        didSet {
            UserDefaults.standard.set(backgroundInterval.rawValue, forKey: "backgroundPollInterval")
            if !isPopoverOpen {
                restartPollingLoop()
            }
        }
    }

    var launchAtLogin: Bool = false
    var statusToast: String? = nil

    private let scanner = ProcessScanner()
    private var pollingTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    init() {
        let saved = UserDefaults.standard.object(forKey: "backgroundPollInterval") as? Int ?? 30
        self.backgroundInterval = BackgroundPollInterval(rawValue: saved) ?? .thirty
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        restartPollingLoop()
        Task { await refreshNow() }
    }

    // MARK: - Derived Collections

    var visibleBaseServers: [ListeningServer] {
        snapshot.servers.filter { showSystemProcesses || !$0.isSystem }
    }

    var filteredServers: [ListeningServer] {
        let base = visibleBaseServers.filter { server in
            if let agent = selectedAgent, server.source != agent {
                return false
            }
            switch selectedFilter {
            case .all: return true
            case .ports: return server.kind == .port
            case .tasks: return server.kind == .task
            case .agents: return server.source.isAgent
            case .orphans: return server.isOrphaned || server.isStale
            }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return base }

        return base.filter { server in
            server.projectName.lowercased().contains(query)
                || server.framework.lowercased().contains(query)
                || server.processName.lowercased().contains(query)
                || server.source.rawValue.lowercased().contains(query)
                || server.commandLine.lowercased().contains(query)
                || server.ports.contains(where: { String($0).contains(query) })
        }
    }

    var activeServerCount: Int {
        visibleBaseServers.count
    }

    var portCount: Int {
        visibleBaseServers.filter { $0.kind == .port }.count
    }

    var taskCount: Int {
        visibleBaseServers.filter { $0.kind == .task }.count
    }

    var orphanCount: Int {
        visibleBaseServers.filter(\.isOrphaned).count
    }

    var hasWarningState: Bool {
        orphanCount > 0 || visibleBaseServers.contains(where: \.isBusy)
    }

    var totalMemoryMB: Double {
        visibleBaseServers.reduce(0) { $0 + $1.memoryMB }
    }

    var formattedTotalMemory: String {
        if totalMemoryMB >= 1024 {
            return String(format: "%.1f GB", totalMemoryMB / 1024.0)
        }
        return String(format: "%.0f MB", totalMemoryMB)
    }

    var sourceCounts: [AgentSessionCount] {
        var counts: [AgentSource: Int] = [:]
        for server in visibleBaseServers {
            counts[server.source, default: 0] += 1
        }
        return counts
            .map { AgentSessionCount(source: $0.key, count: $0.value) }
            .sorted { $0.source.sortPriority < $1.source.sortPriority }
    }

    func toggleAgentFilter(_ source: AgentSource) {
        if selectedAgent == source {
            selectedAgent = nil
        } else {
            selectedAgent = source
            selectedFilter = .all
        }
    }

    func count(for filter: ServerFilter) -> Int {
        let pool = selectedAgent.map { agent in
            visibleBaseServers.filter { $0.source == agent }
        } ?? visibleBaseServers

        switch filter {
        case .all: return pool.count
        case .ports: return pool.filter { $0.kind == .port }.count
        case .tasks: return pool.filter { $0.kind == .task }.count
        case .agents: return pool.filter { $0.source.isAgent }.count
        case .orphans: return pool.filter { $0.isOrphaned || $0.isStale }.count
        }
    }

    // MARK: - Polling

    func refreshNow() async {
        guard !isScanning else { return }
        isScanning = true
        let scannerCopy = scanner
        let result = await Task.detached(priority: .utility) {
            scannerCopy.scan()
        }.value
        snapshot = result
        isScanning = false
    }

    private func restartPollingLoop() {
        pollingTask?.cancel()
        pollingTask = nil

        let intervalSeconds: Double?
        if isPopoverOpen {
            intervalSeconds = 2.5
        } else if backgroundInterval.rawValue > 0 {
            intervalSeconds = Double(backgroundInterval.rawValue)
        } else {
            intervalSeconds = nil
        }

        guard let interval = intervalSeconds else { return }

        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self else { break }
                await self.refreshNow()
            }
        }
    }

    // MARK: - Actions

    func openInBrowser(_ server: ListeningServer) {
        guard let url = server.localhostURL else { return }
        NSWorkspace.shared.open(url)
    }

    func copyURL(_ server: ListeningServer) {
        guard let url = server.localhostURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        showToast("Copied \(url.absoluteString)")
    }

    func revealFolder(_ server: ListeningServer) {
        guard let cwd = server.workingDirectory else { return }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: cwd)
    }

    func killServer(_ server: ListeningServer, force: Bool = false) {
        let pid = server.pid
        let ok = ProcessScanner.terminate(pid: pid, force: force)
        let label = server.isTask ? "\(server.framework) (PID \(pid))" : ":\(server.primaryPort)"
        if ok {
            showToast(force ? "Force-killed \(label)" : "Stopped \(label)")
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                await refreshNow()
            }
        } else {
            showToast("Couldn't stop PID \(pid) (permission denied)")
        }
    }

    func killAllOrphans() {
        let orphans = visibleBaseServers.filter(\.isOrphaned)
        guard !orphans.isEmpty else { return }
        var killed = 0
        for server in orphans {
            if ProcessScanner.terminate(pid: server.pid, force: false) {
                killed += 1
            }
        }
        showToast("Stopped \(killed) orphaned server\(killed == 1 ? "" : "s")")
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            await refreshNow()
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            showToast("Install in /Applications to enable Launch at Login")
        }
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        statusToast = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            self?.statusToast = nil
        }
    }
}
