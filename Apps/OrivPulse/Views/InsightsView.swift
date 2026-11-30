import PulseCore
import PulseDesign
import PulseStore
import SwiftUI

/// Insights: what's actually costly and what to do about it. Honest advice; no "RAM cleaning".
struct InsightsView: View {
    @Environment(PulseModel.self) private var model
    @State private var startupItems: [StartupItem] = []
    @State private var energyToday: [AppUsageSummary] = []

    var body: some View {
        let system = model.snapshot.system
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.xl) {
                if !model.attention.isEmpty {
                    PulseCard {
                        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                            SectionHeader("Needs attention")
                            ForEach(model.attention) { AttentionRow(item: $0) }
                        }
                    }
                }

                HStack(alignment: .top, spacing: PulseSpacing.medium) {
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
                            SectionHeader("Energy", subtitle: "Apps that drain the battery or keep the Mac busy")
                            let now = RankMetric.energy.top(model.snapshot.apps.filter { $0.energyRate >= 0.001 }, limit: 5)
                            if now.isEmpty {
                                Text("No app is using noticeable energy right now.").font(PulseType.detail).foregroundStyle(.secondary)
                            } else {
                                AppRankingList(apps: now, metric: .energy)
                            }
                            if !energyToday.isEmpty {
                                Divider()
                                Text("Last 24 hours, average while running").font(PulseType.sectionLabel).foregroundStyle(.secondary)
                                let top = energyToday.first?.energyAverage ?? 1
                                ForEach(energyToday) { app in
                                    HStack(spacing: PulseSpacing.small) {
                                        AppIconView(bundlePath: app.bundlePath, kind: app.kind)
                                        Text(app.name).lineLimit(1)
                                        Spacer()
                                        UsageBar(fraction: app.energyAverage / max(top, 0.0001), color: MetricKind.energy.color)
                                            .frame(width: PulseLayout.inlineBarWidth)
                                        Text(PulseFormat.power(app.energyAverage)).font(PulseType.metricInline)
                                            .foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture { model.showApp(app.appKey) }
                                }
                            }
                        }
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
        .task(id: model.historyRevision) {
            let now = Date()
            let rows = (try? await model.store?.topApps(DateInterval(start: now.addingTimeInterval(-86_400), end: now), limit: 200)) ?? []
            energyToday = Array(rows.filter { $0.energyAverage > 0.05 }.sorted { $0.energyAverage > $1.energyAverage }.prefix(5))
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
