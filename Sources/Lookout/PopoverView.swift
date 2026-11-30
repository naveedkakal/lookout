import SwiftUI
import AppKit

struct PopoverView: View {
    @Bindable var monitor: ServerMonitor
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            if !monitor.sourceCounts.isEmpty {
                activeAgentsStrip
            }
            filterAndSearchBar

            Divider().opacity(0.35)

            contentArea

            if let toast = monitor.statusToast {
                toastBanner(toast)
            }

            if showSettings {
                settingsDrawer
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            Divider().opacity(0.35)
            footerBar
        }
        .frame(width: 460, height: 530)
        .background(.ultraThinMaterial)
        .onAppear {
            monitor.isPopoverOpen = true
        }
        .onDisappear {
            monitor.isPopoverOpen = false
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "scope")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)

                Text("Lookout")
                    .font(.system(size: 15, weight: .bold))
            }
            .fixedSize()

            HStack(spacing: 5) {
                Text("\(monitor.portCount) \(monitor.portCount == 1 ? "port" : "ports")")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                if monitor.taskCount > 0 {
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text("\(monitor.taskCount) \(monitor.taskCount == 1 ? "task" : "tasks")")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                }
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(monitor.formattedTotalMemory)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(Color.primary.opacity(0.06), in: Capsule())

            Spacer(minLength: 4)

            if monitor.orphanCount > 0 {
                Button {
                    monitor.killAllOrphans()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "trash")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("Kill \(monitor.orphanCount)")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(AgentSource.orphaned.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AgentSource.orphaned.accentColor.opacity(0.15), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Terminate all \(monitor.orphanCount) orphaned server\(monitor.orphanCount == 1 ? "" : "s")")
            }

            Button {
                Task { await monitor.refreshNow() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .rotationEffect(.degrees(monitor.isScanning ? 360 : 0))
                    .animation(
                        monitor.isScanning ? .linear(duration: 0.7).repeatForever(autoreverses: false) : .default,
                        value: monitor.isScanning
                    )
                    .frame(width: 26, height: 26)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Refresh now")
        }
        .padding(.horizontal, 14)
        .padding(.top, 13)
        .padding(.bottom, 10)
    }

    // MARK: - Active Agents Strip

    private var activeAgentsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Text("SOURCES")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.6)

                ForEach(monitor.sourceCounts) { item in
                    let isSelected = monitor.selectedAgent == item.source
                    let isDimmed = monitor.selectedAgent != nil && !isSelected

                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            monitor.toggleAgentFilter(item.source)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(item.source.accentColor)
                                .frame(width: 6, height: 6)
                            Text(item.source.rawValue)
                                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                            Text("\(item.count)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                            if isSelected {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            item.source.accentColor.opacity(isSelected ? 0.24 : 0.10),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                isSelected ? item.source.accentColor.opacity(0.75) : Color.clear,
                                lineWidth: 1
                            )
                        )
                        .opacity(isDimmed ? 0.55 : 1.0)
                    }
                    .buttonStyle(.plain)
                    .help(isSelected ? "Clear \(item.source.rawValue) filter" : "Filter by \(item.source.rawValue)")
                }
            }
            .padding(.horizontal, 14)
        }
        .padding(.bottom, 8)
    }

    // MARK: - Filter & Search

    private var filterAndSearchBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                ForEach(ServerFilter.allCases) { filter in
                    let isSelected = monitor.selectedFilter == filter
                    let count = monitor.count(for: filter)

                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            monitor.selectedFilter = filter
                            if filter == .all {
                                monitor.selectedAgent = nil
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(filter.rawValue)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                            if count > 0 {
                                Text("\(count)")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(
                            Capsule().fill(isSelected ? Color.primary.opacity(0.14) : Color.primary.opacity(0.04))
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                isSelected ? Color.primary.opacity(0.2) : Color.clear,
                                lineWidth: 1
                            )
                        )
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)

                TextField("Filter by port, project, framework, or agent…", text: $monitor.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))

                if !monitor.searchText.isEmpty {
                    Button {
                        monitor.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    // MARK: - Server List

    private var contentArea: some View {
        Group {
            if monitor.filteredServers.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(monitor.filteredServers) { server in
                            ServerRowView(
                                server: server,
                                isExpanded: monitor.expandedPID == server.pid,
                                onToggleExpand: {
                                    monitor.expandedPID = (monitor.expandedPID == server.pid) ? nil : server.pid
                                },
                                onOpen: { monitor.openInBrowser(server) },
                                onCopy: { monitor.copyURL(server) },
                                onReveal: { monitor.revealFolder(server) },
                                onKill: { force in monitor.killServer(server, force: force) }
                            )
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: (monitor.searchText.isEmpty && monitor.selectedAgent == nil) ? "checkmark.seal" : "magnifyingglass")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)

            if let agent = monitor.selectedAgent {
                Text("No \(monitor.selectedFilter == .all ? "servers or tasks" : monitor.selectedFilter.rawValue.lowercased()) for \(agent.rawValue)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)

                Button("Clear \(agent.rawValue) filter") {
                    withAnimation(.snappy(duration: 0.18)) {
                        monitor.selectedAgent = nil
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Text(monitor.searchText.isEmpty ? "All quiet on your ports" : "No matching servers")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)

                Text(
                    monitor.searchText.isEmpty
                        ? "Servers started by Claude, Codex, Antigravity, or your terminal will show up here automatically."
                        : "Try clearing your search or switching filters."
                )
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Toast & Settings

    private func toastBanner(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 11))
            Text(message)
                .font(.system(size: 11, weight: .medium))
            Spacer()
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.08))
    }

    private var settingsDrawer: some View {
        VStack(spacing: 8) {
            Divider().opacity(0.35)

            HStack {
                Text("Background refresh")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $monitor.backgroundInterval) {
                    ForEach(BackgroundPollInterval.allCases) { interval in
                        Text(interval.label).tag(interval)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
                .controlSize(.small)
            }

            HStack {
                Toggle("Show macOS system daemons", isOn: $monitor.showSystemProcesses)
                    .font(.system(size: 11.5))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                Spacer()
            }

            HStack {
                Toggle(
                    "Launch at Login",
                    isOn: Binding(
                        get: { monitor.launchAtLogin },
                        set: { monitor.setLaunchAtLogin($0) }
                    )
                )
                .font(.system(size: 11.5))
                .toggleStyle(.switch)
                .controlSize(.mini)
                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.03))
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack {
            Button {
                withAnimation(.snappy(duration: 0.18)) {
                    showSettings.toggle()
                }
            } label: {
                Label("Preferences", systemImage: showSettings ? "slider.horizontal.3" : "gearshape")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(showSettings ? .primary : .secondary)
            }
            .buttonStyle(.plain)

            Spacer()

            Text("Updated \(monitor.snapshot.scannedAt, style: .time)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)

            Spacer()

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Text("Quit")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q", modifiers: .command)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}
