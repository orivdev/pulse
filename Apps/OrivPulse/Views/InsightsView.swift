import PulseCore
import PulseDesign
import PulseStore
import SwiftUI

/// Insights: what's actually costly and what to do about it. Honest advice; no "RAM cleaning".
struct InsightsView: View {
    @Environment(PulseModel.self) private var model
    @State private var startupItems: [StartupItem] = []

    var body: some View {
        let system = model.snapshot.system
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.xl) {
                if let pause = model.systemPause {
                    PulseCard {
                        HStack(alignment: .top, spacing: PulseSpacing.small) {
                            Image(systemName: StatusLevel.elevated.symbol).foregroundStyle(StatusLevel.elevated.color)
                            VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                                Text(PauseText.title).font(PulseType.bodyEmphasized)
                                Text(PauseText.message(pause) + " Other apps may still be paused: press ⌥⌘Esc to see and resume them.")
                                    .font(PulseType.detail).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: PulseSpacing.small)
                            Button("Dismiss") { model.systemPause = nil }.controlSize(.small)
                        }
                    }
                }
                if !model.attention.isEmpty {
                    PulseCard {
                        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                            SectionHeader("Needs attention")
                            ForEach(model.attention) { AttentionRow(item: $0) }
                        }
                    }
                }

                PulseCard {
                    VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                        SectionHeader("Memory") {
                            StatusBadge(StatusLevel(pressure: system.memory.pressure),
                                        text: "Pressure \(system.memory.pressure.label.lowercased())")
                        }
                        Text(memoryAdvice(system.memory))
                            .font(PulseType.detail)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        MemoryCompositionBar(memory: system.memory, showsLegend: true, height: 10)
                        Text("Largest apps").font(PulseType.sectionLabel).foregroundStyle(.secondary)
                        AppRankingList(apps: RankMetric.memory.top(model.snapshot.apps, limit: 5), metric: .memory)
                    }
                }

                PulseCard {
                    VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                        SectionHeader("Starts automatically",
                                      subtitle: "Launch agents and daemons installed on this Mac. Remove one by uninstalling its app, or turn it off under Login Items ▸ Allow in the Background.") {
                            Button("Open Login Items…") { LoginItem.openSystemSettings() }
                        }
                        if startupItems.isEmpty {
                            Text("No launch agents or daemons found.").font(PulseType.detail).foregroundStyle(.secondary)
                        } else {
                            let running = Dictionary(model.snapshot.processes.compactMap { process in process.path.map { ($0, process) } },
                                                     uniquingKeysWith: { first, _ in first })
                            ForEach(startupItems) { item in
                                StartupRow(item: item, running: item.program.flatMap { running[$0] })
                            }
                        }
                    }
                }
            }
            .padding(PulseSpacing.xl)
            .frame(maxWidth: PulseLayout.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Insights")
        .task {
            startupItems = await Task.detached { StartupItemScanner.scan() }.value
        }
    }

    private func memoryAdvice(_ memory: MemoryStats) -> String {
        switch memory.pressure {
        case .normal:
            "Memory is healthy. macOS keeps free memory busy as a cache on purpose, so a high “used” number is normal and there's nothing to clean."
        case .warning:
            "macOS is compressing memory to keep up. Quitting a large app you're not using will help more than anything else."
        case .critical:
            "Your Mac is short of memory and may slow down. Quit one or more of the largest apps below, starting with ones you aren't using."
        }
    }
}

private struct StartupRow: View {
    let item: StartupItem
    let running: ProcessSample?

    var body: some View {
        HStack(spacing: PulseSpacing.small) {
            AppIconView(bundlePath: item.appBundlePath, kind: item.scope == .system ? .system : .background)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.displayName).lineLimit(1)
                Text("\(item.label) · \(item.scope.rawValue)\(item.keepAlive ? " · Always running" : item.runAtLoad ? " · At login" : "")")
                    .font(PulseType.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let running {
                Text("\(PulseFormat.percent(running.cpuPercent)) · \(running.isAccessible ? PulseFormat.bytes(running.memoryBytes) : "—")")
                    .font(PulseType.metricInline).foregroundStyle(.secondary)
                StatusBadge(.normal, text: "Running")
            }
            Button("Show", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.plistPath)])
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless)
            .help("Show the property list in Finder")
        }
    }
}
