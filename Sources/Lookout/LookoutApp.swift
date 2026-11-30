import SwiftUI

@main
struct LookoutApp: App {
    @State private var monitor = ServerMonitor()

    var body: some Scene {
        MenuBarExtra {
            PopoverView(monitor: monitor)
        } label: {
            MenuBarLabelView(
                count: monitor.activeServerCount,
                hasWarning: monitor.hasWarningState
            )
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarLabelView: View {
    let count: Int
    let hasWarning: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: hasWarning ? "dot.scope" : "scope")
                .symbolRenderingMode(.hierarchical)
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
            }
        }
    }
}
