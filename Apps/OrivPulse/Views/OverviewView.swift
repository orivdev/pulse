import PulseCore
import PulseDesign
import SwiftUI

/// Answers "Is everything OK?" at a glance, then shows what's using the Mac right now.
struct OverviewView: View {
    @Environment(PulseModel.self) private var model
    @State private var sortByMemory = false

    var body: some View {
        let snapshot = model.snapshot
        let system = snapshot.system
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.xl) {
                StatusHeadline()

                LazyVGrid(columns: [GridItem(.adaptive(minimum: PulseLayout.tileMinWidth), spacing: PulseSpacing.medium)],
                          spacing: PulseSpacing.medium) {
                    MetricTile(kind: .cpu, value: PulseFormat.percent(system.cpu.total), numericValue: system.cpu.total,
                               detail: "User \(PulseFormat.percent(system.cpu.user)) · System \(PulseFormat.percent(system.cpu.system))",
                               status: StatusLevel(systemCPU: system.cpu.total),
                               series: model.live.map(\.cpu), seriesMaximum: 100)
                    MetricTile(kind: .memory, value: PulseFormat.bytes(system.memory.used),
                               numericValue: Double(system.memory.used),
                               detail: "of \(PulseFormat.bytes(system.memory.total)) · Swap \(PulseFormat.bytes(system.memory.swapUsed))",
                               status: StatusLevel(pressure: system.memory.pressure),
                               series: model.live.map { $0.memoryFraction * 100 }, seriesMaximum: 100)
                    MetricTile(kind: .network, value: PulseFormat.rate(system.networkInRate),
                               numericValue: system.networkInRate,
                               detail: "Down · Up \(PulseFormat.rate(system.networkOutRate))",
                               series: model.live.map(\.networkIn))
                    if let disk = system.disk {
                        MetricTile(kind: .disk, value: PulseFormat.bytes(disk.free), numericValue: Double(disk.free),
                                   detail: "free of \(PulseFormat.bytes(disk.total))",
                                   status: StatusLevel(diskFreeFraction: disk.total == 0 ? 1 : Double(disk.free) / Double(disk.total)))
                    }
                }

                HStack(alignment: .top, spacing: PulseSpacing.medium) {
                    PulseCard {
                        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                            SectionHeader("Using the most right now") {
                                Picker("Sort", selection: $sortByMemory) {
                                    Text("CPU").tag(false)
                                    Text("Memory").tag(true)
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .fixedSize()
                            }
                            TopAppsList(apps: topApps(snapshot.apps), showMemoryBar: sortByMemory, limit: 6)
                            Button("Show All Apps") { model.section = .apps }
                                .buttonStyle(.link)
                        }
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: PulseSpacing.medium) {
                        AttentionCard()
                        ThisMacCard()
                    }
                    .frame(maxWidth: 380)
                }
            }
            .padding(PulseSpacing.xl)
            .frame(maxWidth: PulseLayout.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Overview")
        .navigationSubtitle(snapshot.date == .distantPast ? "Measuring…" : "Updated \(snapshot.date.formatted(date: .omitted, time: .standard))")
    }

    private func topApps(_ apps: [AppSample]) -> [AppSample] {
        apps.sorted { sortByMemory ? $0.memoryBytes > $1.memoryBytes : $0.cpuPercent > $1.cpuPercent }
    }
}

private struct StatusHeadline: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        let system = model.snapshot.system
        let (level, title, detail) = headline(system)
        HStack(spacing: PulseSpacing.medium) {
            Image(systemName: level.symbol)
                .font(.system(size: 28))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(level.color)
            VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                Text(title).font(PulseType.windowTitle)
                Text(detail).font(PulseType.detail).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func headline(_ system: SystemStats) -> (StatusLevel, String, String) {
        let facts = "Up \(PulseFormat.duration(system.uptime)) · \(system.processCount) processes · \(model.snapshot.apps.filter { $0.kind == .app }.count) apps open"
        if model.snapshot.date == .distantPast { return (.normal, "Measuring your Mac…", "The first reading takes a few seconds.") }
        if let first = model.attention.first {
            let level: StatusLevel = if case .memoryPressure(.critical) = first.kind { .critical } else { .elevated }
            return (level, first.title, first.detail)
        }
        if system.memory.pressure >= .warning {
            return (StatusLevel(pressure: system.memory.pressure), "Memory is under pressure", facts)
        }
        if system.thermal >= .serious {
            return (StatusLevel(thermal: system.thermal), "Your Mac is running hot", facts)
        }
        return (.normal, "Everything looks normal", facts)
    }
}

/// Compact ranked list with inline bars and a hover Quit button.
struct TopAppsList: View {
    @Environment(PulseModel.self) private var model
    let apps: [AppSample]
    var showMemoryBar = false
    var limit = 5

    var body: some View {
        let shown = Array(apps.prefix(limit))
        let maxMemory = Double(shown.map(\.memoryBytes).max() ?? 1)
        VStack(spacing: PulseSpacing.xs) {
            ForEach(shown) { app in
                TopAppRow(app: app, fraction: showMemoryBar ? Double(app.memoryBytes) / max(maxMemory, 1)
                                                            : app.cpuPercent / max(100, shown.first?.cpuPercent ?? 100),
                          metric: showMemoryBar ? .memory : .cpu)
            }
        }
    }
}

private struct TopAppRow: View {
    @Environment(PulseModel.self) private var model
    @State private var hovering = false
    let app: AppSample
    let fraction: Double
    let metric: MetricKind

    var body: some View {
        HStack(spacing: PulseSpacing.small) {
            AppIconView(bundlePath: app.bundlePath, kind: app.kind)
            VStack(alignment: .leading, spacing: PulseSpacing.xs) {
                HStack {
                    Text(app.name).font(PulseType.body).lineLimit(1)
                    if app.processCount > 1 {
                        Text("\(app.processCount)").font(PulseType.badge).foregroundStyle(.secondary)
                            .help("\(app.processCount) processes")
                    }
                    Spacer(minLength: PulseSpacing.small)
                    Text(PulseFormat.percent(app.cpuPercent))
                        .font(PulseType.metricInline)
                        .foregroundStyle(metric == .cpu ? .primary : .secondary)
                        .frame(width: 52, alignment: .trailing)
                    Text(PulseFormat.bytes(app.memoryBytes))
                        .font(PulseType.metricInline)
                        .foregroundStyle(metric == .memory ? .primary : .secondary)
                        .frame(width: 72, alignment: .trailing)
                }
                UsageBar(fraction: fraction, color: metric.color)
            }
            Button {
                model.requestQuit(.app(app))
            } label: {
                Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical)
            }
            .buttonStyle(.borderless)
            .help(app.isControllable ? "Quit \(app.name)…" : (app.restriction.explanation ?? ""))
            .disabled(!app.isControllable)
            .opacity(hovering ? 1 : 0)
            .accessibilityLabel("Quit \(app.name)")
        }
        .padding(.vertical, PulseSpacing.xxs)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu { AppContextMenu(model: model, app: app) }
        .accessibilityElement(children: .combine)
        .accessibilityValue("CPU \(PulseFormat.percent(app.cpuPercent)), memory \(PulseFormat.bytes(app.memoryBytes))")
    }
}

struct AppContextMenu: View {
    let model: PulseModel
    let app: AppSample

    var body: some View {
        Button("Quit \(app.name)…") { model.requestQuit(.app(app)) }
            .disabled(!app.isControllable)
        Divider()
        if let path = app.bundlePath {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
        }
        Button(model.settings.alertRules.mutedAppKeys.contains(app.key) ? "Unmute Alerts" : "Mute Alerts for This App") {
            if model.settings.alertRules.mutedAppKeys.contains(app.key) {
                model.settings.alertRules.mutedAppKeys.remove(app.key)
            } else {
                model.mute(appKey: app.key)
            }
        }
        Button("Copy Name") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(app.name, forType: .string)
        }
    }
}

struct AttentionCard: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                SectionHeader("Needs attention")
                if model.attention.isEmpty {
                    Label("Nothing needs attention", systemImage: StatusLevel.normal.symbol)
                        .foregroundStyle(StatusLevel.normal.color)
                        .font(PulseType.body)
                    Text("Pulse lets you know when an app uses a lot of CPU for a long time, or memory runs low.")
                        .font(PulseType.detail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(model.attention) { item in
                        AttentionRow(item: item)
                    }
                }
            }
        }
    }
}

struct AttentionRow: View {
    @Environment(PulseModel.self) private var model
    let item: AttentionItem

    var body: some View {
        HStack(alignment: .top, spacing: PulseSpacing.small) {
            Image(systemName: StatusLevel.elevated.symbol)
                .foregroundStyle(StatusLevel.elevated.color)
            VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                Text(item.title).font(PulseType.bodyEmphasized)
                Text(item.detail).font(PulseType.detail).foregroundStyle(.secondary)
            }
            Spacer(minLength: PulseSpacing.small)
            if case let .sustainedCPU(key) = item.kind, let app = model.app(forKey: key), app.isControllable {
                Button("Quit…") { model.requestQuit(.app(app)) }
                    .controlSize(.small)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ThisMacCard: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        let system = model.snapshot.system
        PulseCard {
            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                SectionHeader("This Mac")
                Grid(alignment: .leading, horizontalSpacing: PulseSpacing.large, verticalSpacing: PulseSpacing.small) {
                    fact("Temperature", system.thermal.label, level: StatusLevel(thermal: system.thermal))
                    fact("Memory pressure", system.memory.pressure.label, level: StatusLevel(pressure: system.memory.pressure))
                    if let battery = system.battery {
                        fact("Battery", "\(Int((battery.level * 100).rounded()))%" + (battery.isCharging ? " · Charging" : battery.isOnACPower ? " · On power" : ""))
                    }
                    fact("Uptime", PulseFormat.duration(system.uptime))
                    fact("Processes", "\(system.processCount) · \(system.threadCount) threads")
                }
                CoreBars(cpu: system.cpu)
            }
        }
    }

    private func fact(_ title: String, _ value: String, level: StatusLevel? = nil) -> some View {
        GridRow {
            Text(title).font(PulseType.detail).foregroundStyle(.secondary)
            HStack(spacing: PulseSpacing.xs) {
                if let level, level != .normal {
                    Image(systemName: level.symbol).foregroundStyle(level.color).font(PulseType.caption)
                }
                Text(value).font(PulseType.detail).monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Per-core load, efficiency cores first (the kernel lists them first on Apple silicon).
struct CoreBars: View {
    let cpu: CPUStats

    var body: some View {
        if !cpu.cores.isEmpty {
            VStack(alignment: .leading, spacing: PulseSpacing.xs) {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(Array(cpu.cores.enumerated()), id: \.offset) { index, load in
                        let isEfficiency = index < cpu.efficiencyCoreCount
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 2).fill(.quaternary)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(MetricKind.cpu.color.opacity(isEfficiency ? 0.55 : 1))
                                .frame(height: max(28 * load / 100, load > 0 ? 1 : 0))
                        }
                        .frame(width: 8, height: 28)
                        .help("\(isEfficiency ? "Efficiency" : "Performance") core \(index + 1): \(PulseFormat.percent(load))")
                    }
                }
                if cpu.efficiencyCoreCount > 0 {
                    Text("\(cpu.efficiencyCoreCount) efficiency · \(cpu.performanceCoreCount) performance cores")
                        .font(PulseType.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("CPU cores")
            .accessibilityValue(cpu.cores.map { PulseFormat.percent($0) }.joined(separator: ", "))
        }
    }
}
