import PulseCore
import PulseDesign
import PulseStore
import SwiftUI

/// Insights: what's actually costly and what to do about it. Honest advice; no "RAM cleaning".
struct InsightsView: View {
    @Environment(PulseModel.self) private var model
    /// `nil` until the first look, so a list still loading doesn't claim there's nothing.
    @State private var startupItems: [StartupItem]?
    @State private var showsOnlyRunning = false

    var body: some View {
        let system = model.snapshot.system
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.xl) {
                if model.noticeCount > 0 {
                    VStack(spacing: PulseSpacing.small) {
                        ForEach(model.attention) { AttentionNotice(item: $0) }
                        SystemPauseNotice()
                    }
                }

                PulseCard {
                    VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                        SectionHeader("Memory") {
                            let text = "Pressure \(system.memory.pressure.label.lowercased())"
                            if system.memory.pressure == .normal {
                                Text(text).font(PulseType.caption).foregroundStyle(.secondary)
                            } else {
                                StatusBadge(StatusLevel(pressure: system.memory.pressure), text: text)
                            }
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

                PulseCard { startup }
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

    @ViewBuilder private var startup: some View {
        let running = Dictionary(model.snapshot.processes.compactMap { process in process.path.map { ($0, process) } },
                                 uniquingKeysWith: { first, _ in first })
        let items = startupItems ?? []
        let active = items.filter { $0.identifyingProgram.map { running[$0] != nil } ?? false }
        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
            SectionHeader("Starts automatically",
                          subtitle: "Background helpers that apps installed. Turn them off in System Settings ▸ Login Items.") {
                HStack(spacing: PulseSpacing.small) {
                    if !items.isEmpty {
                        Picker("Show", selection: $showsOnlyRunning) {
                            Text("All (\(items.count))").tag(false)
                            Text("Running (\(active.count))").tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    Button("Open Login Items…") { LoginItem.openSystemSettings() }.fixedSize()
                }
            }
            if startupItems == nil {
                Text("Looking for startup items…").font(PulseType.detail).foregroundStyle(.secondary)
            } else if items.isEmpty {
                Text("No launch agents or daemons found.").font(PulseType.detail).foregroundStyle(.secondary)
            } else if showsOnlyRunning, active.isEmpty {
                Text("None of them is running right now.").font(PulseType.detail).foregroundStyle(.secondary)
            } else {
                ForEach(showsOnlyRunning ? active : items) { item in
                    StartupRow(item: item, running: item.identifyingProgram.flatMap { running[$0] })
                }
            }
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
                if running.isAccessible {
                    Text("\(PulseFormat.percent(running.cpuPercent)) · \(PulseFormat.bytes(running.memoryBytes))")
                        .font(PulseType.metricInline).foregroundStyle(.secondary)
                }
                HStack(spacing: PulseSpacing.xs) {
                    Circle().fill(StatusLevel.normal.color).frame(width: 6, height: 6)
                    Text("Running").font(PulseType.caption).foregroundStyle(.secondary)
                }
                .fixedSize()
            }
            Button("Show", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.plistPath)])
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless)
            .help("Show the property list in Finder")
        }
    }
}
