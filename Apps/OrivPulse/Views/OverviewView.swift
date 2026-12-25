import PulseCore
import PulseDesign
import SwiftUI

/// Answers "Is my Mac OK?" at a glance, then shows what's driving the load right now.
struct OverviewView: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        let snapshot = model.snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.xl) {
                StatusStrip()
                VitalTiles()
                HStack(alignment: .top, spacing: PulseSpacing.medium) {
                    TopAppsCard()
                        .frame(maxWidth: .infinity)
                        .layoutPriority(1)
                    ThisMacCard()
                        .frame(minWidth: 300, maxWidth: 380)
                }
            }
            .padding(PulseSpacing.xl)
            .frame(maxWidth: PulseLayout.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Overview")
        .navigationSubtitle(snapshot.date == .distantPast ? "Measuring…" : "Updated \(snapshot.date.formatted(date: .omitted, time: .standard))")
    }
}

// MARK: Status

/// One calm line when all is well; attention items appear inline, with their action, only when needed.
private struct StatusStrip: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        let system = model.snapshot.system
        let (level, title) = headline(system)
        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
            HStack(spacing: PulseSpacing.medium) {
                Image(systemName: level.symbol)
                    .font(.system(size: 26))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(level.color)
                VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                    Text(title).font(PulseType.windowTitle)
                    Text(facts(system)).font(PulseType.detail).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)

            if !model.attention.isEmpty {
                VStack(spacing: PulseSpacing.small) {
                    ForEach(model.attention) { item in
                        AttentionRow(item: item)
                    }
                }
                .padding(PulseSpacing.medium)
                .background(StatusLevel(attention: model.attention).color.opacity(0.1),
                            in: RoundedRectangle(cornerRadius: PulseRadius.panel, style: .continuous))
            }
        }
    }

    private func facts(_ system: SystemStats) -> String {
        if model.snapshot.date == .distantPast { return "The first reading takes a few seconds." }
        let apps = model.snapshot.apps.reduce(0) { $0 + ($1.kind == .app ? 1 : 0) }
        return "Up \(PulseFormat.duration(system.uptime)) · \(apps) apps open · \(system.processCount) processes"
    }

    private func headline(_ system: SystemStats) -> (StatusLevel, String) {
        if model.snapshot.date == .distantPast { return (.normal, "Measuring your Mac…") }
        if model.isMonitoringPaused { return (.elevated, "Monitoring is paused") }
        if !model.attention.isEmpty {
            return (StatusLevel(attention: model.attention), model.attention.count == 1 ? "One thing needs attention" : "\(model.attention.count) things need attention")
        }
        if system.memory.pressure >= .warning { return (StatusLevel(pressure: system.memory.pressure), "Memory is under pressure") }
        if system.thermal >= .serious { return (StatusLevel(thermal: system.thermal), "Your Mac is running hot") }
        // The tiles below use the same levels, so this line never says all is well above a warning.
        let cpu = StatusLevel(systemCPU: system.cpu.total)
        if cpu != .normal { return (cpu, "Your Mac is busy") }
        if let disk = system.disk, StatusLevel(diskFreeFraction: disk.freeFraction) != .normal {
            return (StatusLevel(diskFreeFraction: disk.freeFraction), "Storage is low")
        }
        return (.normal, "Everything looks normal")
    }
}

extension StatusLevel {
    init(_ item: AttentionItem) { self = item.isCritical ? .critical : .elevated }

    /// The most serious of the items.
    init(attention: [AttentionItem]) { self = attention.map { StatusLevel($0) }.max() ?? .normal }
}

struct AttentionRow: View {
    @Environment(PulseModel.self) private var model
    let item: AttentionItem

    var body: some View {
        HStack(alignment: .top, spacing: PulseSpacing.small) {
            Image(systemName: StatusLevel(item).symbol)
                .foregroundStyle(StatusLevel(item).color)
            VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                Text(item.title).font(PulseType.bodyEmphasized)
                Text(item.detail).font(PulseType.detail).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: PulseSpacing.small)
            if case let .sustainedCPU(key) = item.kind, let app = model.app(forKey: key) {
                Button("Show") { model.showApp(key) }
                    .controlSize(.small)
                if app.isControllable {
                    Button("Quit…") { model.requestQuit(.app(app)) }
                        .controlSize(.small)
                }
            }
            if case .lowStorage = item.kind {
                Button("Review Storage") { model.openMainWindow(section: .storage) }
                    .controlSize(.small)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Tiles

private struct VitalTiles: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        let system = model.snapshot.system
        let live = model.live
        LazyVGrid(columns: [GridItem(.adaptive(minimum: PulseLayout.tileMinWidth), spacing: PulseSpacing.medium)],
                  spacing: PulseSpacing.medium) {
            let cpuSeries = live.map(\.cpu)
            MetricTile(kind: .cpu, value: PulseFormat.percent(system.cpu.total),
                       detail: "User \(PulseFormat.percent(system.cpu.user)) · System \(PulseFormat.percent(system.cpu.system))",
                       status: StatusLevel(systemCPU: system.cpu.total),
                       series: cpuSeries, seriesMaximum: Sparkline.scale(for: cpuSeries, floor: 30, ceiling: 100))

            MetricTile(kind: .memory, value: PulseFormat.bytes(system.memory.used),
                       detail: "of \(PulseFormat.bytes(system.memory.total)) · Swap \(PulseFormat.bytes(system.memory.swapUsed))",
                       status: StatusLevel(pressure: system.memory.pressure)) {
                MemoryCompositionBar(memory: system.memory, height: 10)
            }

            // The whole Mac when the battery's power meter is available, otherwise macOS's app estimates.
            let energySeries = system.power != nil ? live.compactMap(\.power) : live.map(\.energy)
            MetricTile(kind: .energy, value: PulseFormat.power(system.power ?? live.last?.energy ?? 0), detail: energyDetail(system)) {
                Sparkline(values: energySeries, color: MetricKind.energy.color,
                          maximum: Sparkline.scale(for: energySeries, floor: 1, ceiling: .infinity))
            }

            if let disk = system.disk {
                let used = disk.total == 0 ? 0 : 1 - Double(disk.free) / Double(disk.total)
                MetricTile(kind: .disk, value: "\(PulseFormat.bytes(disk.free)) free",
                           detail: "of \(PulseFormat.bytes(disk.total))",
                           status: StatusLevel(diskFreeFraction: 1 - used)) {
                    UsageBar(fraction: used, color: MetricKind.disk.color, height: 10)
                }
            }
        }
    }

    private func energyDetail(_ system: SystemStats) -> String {
        let source = system.power != nil ? "Whole Mac" : "Apps"
        guard let battery = system.battery else { return "\(source) · Thermal \(system.thermal.label.lowercased())" }
        let level = "\(Int((battery.level * 100).rounded()))%"
        if battery.isCharging { return "\(source) · Battery \(level), charging" }
        if battery.isOnACPower { return "\(source) · Battery \(level), plugged in" }
        if let minutes = battery.minutesRemaining { return "\(source) · Battery \(level), \(PulseFormat.duration(TimeInterval(minutes * 60))) left" }
        return "\(source) · Battery \(level)"
    }
}

// MARK: Top apps

enum RankMetric: String, CaseIterable, Identifiable {
    case cpu, memory, energy
    var id: String { rawValue }
    var title: String { kind.title }
    var kind: MetricKind {
        switch self {
        case .cpu: .cpu
        case .memory: .memory
        case .energy: .energy
        }
    }

    func value(_ app: AppSample) -> Double {
        switch self {
        case .cpu: app.cpuPercent
        case .memory: Double(app.memoryBytes)
        case .energy: app.energyRate
        }
    }

    func format(_ app: AppSample) -> String {
        switch self {
        case .cpu: PulseFormat.percent(app.cpuPercent)
        case .memory: PulseFormat.bytes(app.memoryBytes)
        case .energy: PulseFormat.power(app.energyRate)
        }
    }

    func top(_ apps: [AppSample], limit: Int) -> [AppSample] {
        Array(apps.sorted { value($0) != value($1) ? value($0) > value($1) : $0.name < $1.name }.prefix(limit))
    }
}

private struct TopAppsCard: View {
    @Environment(PulseModel.self) private var model
    @AppStorage("overviewRankMetric") private var metric: RankMetric = .cpu

    var body: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                SectionHeader("Top apps") {
                    Picker("Rank by", selection: $metric) {
                        ForEach(RankMetric.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                AppRankingList(apps: metric.top(model.snapshot.apps, limit: 6), metric: metric)
                Button("Show All in Activity") {
                    model.activityMode = .apps
                    model.section = .activity
                }
                .buttonStyle(.link)
            }
        }
    }
}

/// Ranked apps with the ranking metric emphasised and a compact bar beside it.
/// Rows open the app in Activity; Quit appears on hover and in the context menu.
struct AppRankingList: View {
    @Environment(PulseModel.self) private var model
    let apps: [AppSample]
    let metric: RankMetric

    var body: some View {
        let top = max(apps.map(metric.value).max() ?? 1, metric == .cpu ? 100 : 0.0001)
        VStack(spacing: PulseSpacing.xxs) {
            ForEach(apps) { app in
                AppRankingRow(app: app, metric: metric, fraction: metric.value(app) / top)
            }
            if apps.isEmpty {
                Text("Nothing to show yet.").font(PulseType.detail).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct AppRankingRow: View {
    @Environment(PulseModel.self) private var model
    @State private var hovering = false
    let app: AppSample
    let metric: RankMetric
    let fraction: Double

    var body: some View {
        HStack(spacing: PulseSpacing.small) {
            AppIconView(bundlePath: app.bundlePath, kind: app.kind)
            Text(app.name).font(PulseType.body).lineLimit(1)
            if app.processCount > 1 {
                Text(verbatim: "\(app.processCount)").font(PulseType.badge).foregroundStyle(.tertiary)
                    .help("\(app.processCount) processes")
            }
            Spacer(minLength: PulseSpacing.small)
            UsageBar(fraction: fraction, color: metric.kind.color)
                .frame(width: PulseLayout.inlineBarWidth)
            Text(metric.format(app))
                .font(PulseType.metricInline)
                .frame(width: 64, alignment: .trailing)
            Text(metric == .memory ? PulseFormat.percent(app.cpuPercent) : PulseFormat.bytes(app.memoryBytes))
                .font(PulseType.metricInline)
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
            Button {
                model.requestQuit(.app(app))
            } label: {
                Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical)
            }
            .buttonStyle(.borderless)
            .help(app.isControllable ? "Quit \(app.name)…" : (app.restriction.explanation ?? ""))
            .disabled(!app.isControllable)
            .opacity(hovering && app.isControllable ? 1 : 0)
            .accessibilityHidden(true)
        }
        .padding(.vertical, PulseSpacing.xs)
        .padding(.horizontal, PulseSpacing.xs)
        .background(hovering ? Color.primary.opacity(0.05) : .clear,
                    in: RoundedRectangle(cornerRadius: PulseRadius.control, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { model.showApp(app.key) }
        .contextMenu { AppContextMenu(model: model, app: app) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue("\(metric.title) \(metric.format(app))")
        .accessibilityHint("Shows the app in Activity")
        .accessibilityAction { model.showApp(app.key) }
        .accessibilityAction(named: "Quit") { if app.isControllable { model.requestQuit(.app(app)) } }
    }
}

struct AppContextMenu: View {
    let model: PulseModel
    let app: AppSample

    var body: some View {
        Button("Show in Activity") { model.showApp(app.key) }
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

// MARK: This Mac

private struct ThisMacCard: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        let system = model.snapshot.system
        PulseCard {
            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                SectionHeader("This Mac")
                VStack(spacing: PulseSpacing.small) {
                    fact("Temperature", system.thermal.label, level: StatusLevel(thermal: system.thermal))
                    fact("Memory pressure", system.memory.pressure.label, level: StatusLevel(pressure: system.memory.pressure))
                    fact("Network", "↓ \(PulseFormat.rate(system.networkInRate))   ↑ \(PulseFormat.rate(system.networkOutRate))")
                    if let battery = system.battery {
                        fact("Battery", "\(Int((battery.level * 100).rounded()))%" + (battery.isCharging ? " · Charging" : battery.isOnACPower ? " · On power" : ""))
                    }
                    fact("Uptime", PulseFormat.duration(system.uptime))
                    fact("Processes", "\(system.processCount) · \(system.threadCount) threads")
                }
                Divider()
                Text("CPU cores").font(PulseType.sectionLabel).foregroundStyle(.secondary)
                CoreClusterView(cpu: system.cpu)
            }
        }
    }

    private func fact(_ title: String, _ value: String, level: StatusLevel? = nil) -> some View {
        HStack(spacing: PulseSpacing.xs) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: PulseSpacing.small)
            if let level, level != .normal {
                Image(systemName: level.symbol).foregroundStyle(level.color).font(PulseType.caption)
            }
            Text(value).monospacedDigit().lineLimit(1)
        }
        .font(PulseType.detail)
        .accessibilityElement(children: .combine)
    }
}
