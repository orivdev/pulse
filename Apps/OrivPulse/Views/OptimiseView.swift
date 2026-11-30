import PulseCore
import PulseDesign
import PulseStore
import SwiftUI

/// Honest optimisation: find what's actually costly and act on it. No "RAM cleaning".
struct OptimiseView: View {
    @Environment(PulseModel.self) private var model
    @State private var startupItems: [StartupItem] = []
    @State private var energyToday: [AppUsageSummary] = []

    var body: some View {
        let system = model.snapshot.system
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.xl) {
                AttentionCard()

                PulseCard {
                    VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                        SectionHeader("Memory") {
                            StatusBadge(StatusLevel(pressure: system.memory.pressure),
                                        text: "Pressure \(system.memory.pressure.label.lowercased())")
                        }
                        Text(memoryAdvice(system.memory))
                            .font(PulseType.body)
                            .fixedSize(horizontal: false, vertical: true)
                        MemoryBreakdown(memory: system.memory)
                        Text("Largest apps").font(PulseType.sectionLabel).foregroundStyle(.secondary)
                        TopAppsList(apps: model.snapshot.apps.sorted { $0.memoryBytes > $1.memoryBytes },
                                    showMemoryBar: true, limit: 5)
                    }
                }

                PulseCard {
                    VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                        SectionHeader("Energy", subtitle: "Apps that drain the battery or keep the Mac busy")
                        let now = model.snapshot.apps.filter { $0.energyRate >= 0.001 }.sorted { $0.energyRate > $1.energyRate }.prefix(5)
                        if now.isEmpty {
                            Text("No app is using noticeable energy right now.").font(PulseType.detail).foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(now)) { app in
                                HStack(spacing: PulseSpacing.small) {
                                    AppIconView(bundlePath: app.bundlePath, kind: app.kind)
                                    Text(app.name).lineLimit(1)
                                    Spacer()
                                    Text(PulseFormat.power(app.energyRate)).font(PulseType.metricInline)
                                }
                            }
                        }
                        if !energyToday.isEmpty {
                            Divider()
                            Text("Most energy in the last 24 hours (average while running)")
                                .font(PulseType.sectionLabel).foregroundStyle(.secondary)
                            ForEach(energyToday) { app in
                                HStack(spacing: PulseSpacing.small) {
                                    AppIconView(bundlePath: app.bundlePath, kind: app.kind, size: 18)
                                    Text(app.name).lineLimit(1)
                                    Spacer()
                                    Text(PulseFormat.power(app.energyAverage)).font(PulseType.metricInline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                PulseCard {
                    VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                        SectionHeader("Starts automatically", subtitle: "Background items installed on this Mac") {
                            Button("Open Login Items Settings") { LoginItem.openSystemSettings() }
                        }
                        Text("Apps added in System Settings ▸ General ▸ Login Items are managed by macOS and listed there. The items below are launch agents and daemons. Remove them by uninstalling their app, or in Login Items under “Allow in the Background”.")
                            .font(PulseType.detail).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if startupItems.isEmpty {
                            Text("No launch agents or daemons found.").font(PulseType.detail).foregroundStyle(.secondary)
                        } else {
                            ForEach(startupItems) { item in StartupRow(item: item) }
                        }
                    }
                }
            }
            .padding(PulseSpacing.xl)
            .frame(maxWidth: PulseLayout.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Optimise")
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

private struct MemoryBreakdown: View {
    let memory: MemoryStats

    var body: some View {
        let total = Double(max(memory.total, 1))
        let parts: [(String, UInt64, Color)] = [
            ("App", memory.app, MetricKind.memory.color),
            ("Wired", memory.wired, MetricKind.memory.color.opacity(0.65)),
            ("Compressed", memory.compressed, MetricKind.memory.color.opacity(0.4)),
            ("Cached files", memory.cached, Color.secondary.opacity(0.25)),
        ]
        VStack(alignment: .leading, spacing: PulseSpacing.small) {
            GeometryReader { geometry in
                HStack(spacing: 1) {
                    ForEach(parts, id: \.0) { part in
                        Rectangle().fill(part.2).frame(width: max(geometry.size.width * Double(part.1) / total - 1, 0))
                    }
                    Spacer(minLength: 0)
                }
                .background(.quaternary)
                .clipShape(RoundedRectangle(cornerRadius: PulseRadius.badge, style: .continuous))
            }
            .frame(height: 10)
            .accessibilityHidden(true)
            HStack(spacing: PulseSpacing.large) {
                ForEach(parts, id: \.0) { part in
                    HStack(spacing: PulseSpacing.xs) {
                        Circle().fill(part.2).frame(width: 8, height: 8)
                        Text("\(part.0) \(PulseFormat.bytes(part.1))").font(PulseType.caption).monospacedDigit()
                    }
                }
                Spacer()
                Text("Swap \(PulseFormat.bytes(memory.swapUsed))").font(PulseType.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct StartupRow: View {
    @Environment(PulseModel.self) private var model
    let item: StartupItem

    var body: some View {
        let running = item.program.flatMap { program in model.snapshot.processes.first { $0.path == program } }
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
