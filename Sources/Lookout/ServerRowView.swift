import SwiftUI

struct ServerRowView: View {
    let server: ListeningServer
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onOpen: () -> Void
    let onCopy: () -> Void
    let onReveal: () -> Void
    let onKill: (Bool) -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            mainRow
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.snappy(duration: 0.2)) {
                        onToggleExpand()
                    }
                }

            if isExpanded {
                inspectorDrawer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(rowBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(rowBorder, lineWidth: 1)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }

    private var rowBackground: Color {
        if isExpanded {
            return Color.primary.opacity(0.08)
        }
        if isHovered {
            return Color.primary.opacity(0.06)
        }
        return Color.primary.opacity(0.03)
    }

    private var rowBorder: Color {
        if server.isOrphaned {
            return server.source.accentColor.opacity(isHovered || isExpanded ? 0.55 : 0.3)
        }
        if isExpanded {
            return Color.primary.opacity(0.16)
        }
        return Color.primary.opacity(isHovered ? 0.12 : 0.06)
    }

    private var mainRow: some View {
        HStack(spacing: 10) {
            portBadge

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(server.projectName)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text(server.framework)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.07), in: Capsule())

                    if server.isStale && !server.isOrphaned {
                        Text(server.isTask ? "Stalled?" : "Idle")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                }

                HStack(spacing: 6) {
                    sourcePill

                    Text("·")
                        .foregroundStyle(.tertiary)

                    Text(server.formattedUptime)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)

                    if let path = server.displayPath, path != server.projectName {
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(path)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                }
            }

            Spacer(minLength: 4)

            if isHovered {
                hoverActions
            } else {
                metricsColumn
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var portBadge: some View {
        Group {
            if server.isTask {
                VStack(spacing: 2) {
                    Image(systemName: "gearshape.2.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(server.source.accentColor)
                    Text("TASK")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(server.source.accentColor.opacity(0.9))
                }
                .frame(width: 58, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(server.source.accentColor.opacity(0.09))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            server.source.accentColor.opacity(0.32),
                            style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                        )
                )
            } else {
                VStack(spacing: 1) {
                    Text(":\(server.primaryPort)")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(server.source.accentColor)

                    if server.ports.count > 1 {
                        Text("+\(server.ports.count - 1)")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 58, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(server.source.accentColor.opacity(0.13))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(server.source.accentColor.opacity(0.28), lineWidth: 1)
                )
            }
        }
    }

    private var sourcePill: some View {
        HStack(spacing: 3) {
            Image(systemName: server.source.symbolName)
                .font(.system(size: 8.5, weight: .bold))
            Text(server.source.rawValue)
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(server.source.accentColor)
    }

    private var metricsColumn: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 3) {
                Circle()
                    .fill(cpuColor)
                    .frame(width: 5, height: 5)
                Text(server.formattedCPU)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(server.cpuPercent >= 25 ? cpuColor : .primary)
            }
            Text(server.formattedMemory)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 56, alignment: .trailing)
    }

    private var cpuColor: Color {
        if server.cpuPercent >= 50 { return .red }
        if server.cpuPercent >= 20 { return .orange }
        if server.cpuPercent >= 2 { return .green }
        return .secondary.opacity(0.5)
    }

    private var hoverActions: some View {
        HStack(spacing: 4) {
            if server.localhostURL != nil {
                actionButton(systemName: "safari", help: "Open http://localhost:\(server.primaryPort)", action: onOpen)
                actionButton(systemName: "doc.on.doc", help: "Copy URL", action: onCopy)
            } else if server.workingDirectory != nil {
                actionButton(systemName: "folder", help: "Reveal folder in Finder", action: onReveal)
            }
            actionButton(
                systemName: "xmark",
                help: "Stop process (SIGTERM)",
                tint: .red,
                action: { onKill(false) }
            )
        }
    }

    private func actionButton(
        systemName: String,
        help: String,
        tint: Color = .primary,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint == .red ? .red : .primary)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(tint == .red ? Color.red.opacity(0.14) : Color.primary.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var inspectorDrawer: some View {
        VStack(alignment: .leading, spacing: 7) {
            Divider()
                .opacity(0.4)

            if server.ports.count > 1 {
                detailRow(
                    label: "Ports",
                    value: server.ports.map { ":\($0)" }.joined(separator: ", "),
                    monospaced: true
                )
            }

            detailRow(label: "PID", value: "\(server.pid)  (PPID \(server.ppid))", monospaced: true)

            if !server.parentChainSummary.isEmpty {
                detailRow(label: "Tree", value: server.parentChainSummary, monospaced: true)
            }

            if let path = server.displayPath {
                HStack(alignment: .top, spacing: 8) {
                    Text("Dir")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .frame(width: 42, alignment: .leading)
                    Text(path)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Spacer()
                    Button("Reveal") {
                        onReveal()
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
                }
            }

            detailRow(label: "Cmd", value: server.commandLine, monospaced: true)

            HStack(spacing: 8) {
                if server.localhostURL != nil {
                    Button {
                        onOpen()
                    } label: {
                        Label("Open", systemImage: "arrow.up.right.square")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if server.workingDirectory != nil {
                    Button {
                        onReveal()
                    } label: {
                        Label("Folder", systemImage: "folder")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Spacer()

                Button(role: .destructive) {
                    onKill(true)
                } label: {
                    Label("Force Kill", systemImage: "bolt.slash.fill")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.small)
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }

    private func detailRow(label: String, value: String, monospaced: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.tertiary)
                .frame(width: 42, alignment: .leading)
            Text(value)
                .font(monospaced ? .system(size: 10.5, design: .monospaced) : .system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .textSelection(.enabled)
        }
    }
}
