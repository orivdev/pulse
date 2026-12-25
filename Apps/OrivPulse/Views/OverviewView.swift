import PulseCore
import PulseDesign
import SwiftUI

/// Answers "Is my Mac OK?" at a glance, then shows what's driving the load right now.
struct OverviewView: View {
    @Environment(PulseModel.self) private var model
    @State private var usesTwoTileColumns = false
    @State private var stacksCards = false

    var body: some View {
        let snapshot = model.snapshot
        let cards = stacksCards ? AnyLayout(VStackLayout(spacing: PulseSpacing.medium))
                                : AnyLayout(HStackLayout(alignment: .top, spacing: PulseSpacing.medium))
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.large) {
                StatusStrip()
                Group {
                    VitalTiles(columns: usesTwoTileColumns ? 2 : 4)
                    cards {
                        TopAppsCard()
                            .frame(maxWidth: .infinity)
                            .layoutPriority(1)
                        ThisMacCard()
                            .frame(minWidth: 300, maxWidth: stacksCards ? .infinity : 380)
                    }
                    // Both cards take the taller one's height.
                    .fixedSize(horizontal: false, vertical: true)
                }
                // Old readings, not live ones.
                .opacity(model.isMonitoringPaused ? 0.7 : 1)
            }
            .padding(PulseSpacing.xl)
            .frame(maxWidth: PulseLayout.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .isNarrower(than: PulseLayout.tileGridBreakpoint, $usesTwoTileColumns)
        .isNarrower(than: PulseLayout.compactBreakpoint, $stacksCards)
        .navigationTitle("Overview")
        .navigationSubtitle(subtitle(snapshot.date))
    }

    private func subtitle(_ date: Date) -> String {
        if date == .distantPast { return "Measuring…" }
        let time = date.formatted(date: .omitted, time: .standard)
        return model.isMonitoringPaused ? "Paused · last updated \(time)" : "Updated \(time)"
    }
}

// MARK: Status

/// One calm line when all is well; notices appear below it, with their cause and action, only when needed.
private struct StatusStrip: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        let headline = headline(model.snapshot.system)
        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
            HStack(spacing: PulseSpacing.medium) {
                Image(systemName: headline.symbol)
                    .font(.system(size: 26))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(headline.color)
                VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                    Text(headline.title).font(PulseType.windowTitle)
                    Text(facts(model.snapshot.system)).font(PulseType.detail).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            if model.isMonitoringPaused || model.noticeCount > 0 {
                VStack(spacing: PulseSpacing.small) {
                    if model.isMonitoringPaused { MonitoringPausedNotice() }
                    ForEach(model.attention) { AttentionNotice(item: $0) }
                    SystemPauseNotice()
                }
            }
        }
    }

    private func facts(_ system: SystemStats) -> String {
        if model.snapshot.date == .distantPast { return "The first reading takes a few seconds." }
        if model.isMonitoringPaused {
            return "Showing the last readings, from \(model.snapshot.date.formatted(date: .omitted, time: .shortened))"
        }
        let apps = model.snapshot.apps.reduce(0) { $0 + ($1.kind == .app ? 1 : 0) }
        return "Up \(PulseFormat.duration(system.uptime)) · \(apps) apps open · \(system.processCount.formatted()) processes"
    }

    /// Follows the notices and the tiles, so it never says all is well above a warning.
    private func headline(_ system: SystemStats) -> (symbol: String, color: Color, title: String) {
        func line(_ level: StatusLevel, _ title: String) -> (symbol: String, color: Color, title: String) {
            (level.symbol, level.color, title)
        }
        if model.snapshot.date == .distantPast { return ("gauge.with.needle", PulseColor.brand, "Measuring your Mac…") }
        if model.isMonitoringPaused { return ("pause.circle.fill", PulseColor.brand, "Monitoring is paused") }
        if model.noticeCount > 0 {
            return line(max(.elevated, StatusLevel(attention: model.attention)),
                        model.noticeCount == 1 ? "One thing needs attention" : "\(model.noticeCount) things need attention")
        }
        // Short-lived conditions, before they last long enough for a notice.
        let pressure = StatusLevel(pressure: system.memory.pressure)
        if pressure != .normal { return line(pressure, "Memory is under pressure") }
        let thermal = StatusLevel(thermal: system.thermal)
        if thermal != .normal { return line(thermal, "Your Mac is running hot") }
        let cpu = StatusLevel(systemCPU: system.cpu.total)
        if cpu != .normal { return line(cpu, "Your Mac is busy") }
        let storage = system.disk.map { StatusLevel(diskFreeFraction: $0.freeFraction) } ?? .normal
        if storage != .normal { return line(storage, "Storage is low") }
        return line(.normal, "Everything looks normal")
    }
}

extension StatusLevel {
    init(_ item: AttentionItem) { self = item.isCritical ? .critical : .elevated }

    /// The most serious of the items.
    init(attention: [AttentionItem]) { self = attention.map { StatusLevel($0) }.max() ?? .normal }
}

/// Something that needs attention: what, why, and the button that helps.
struct AttentionNotice: View {
    @Environment(PulseModel.self) private var model
    let item: AttentionItem
    /// In the menu bar panel: one short button, so the text keeps its width.
    var isCompact = false

    var body: some View {
        NoticeBanner(tone: item.isCritical ? .critical : .elevated, title: item.title, detail: item.detail) {
            Group {
                switch item.kind {
                case let .sustainedCPU(key):
                    if let app = model.app(forKey: key) {
                        Button("Show") { model.showApp(key) }
                        if app.isControllable, !isCompact { Button("Quit…") { model.requestQuit(.app(app)) } }
                    }
                case .memoryPressure:
                    Button(isCompact ? "Review" : "Review Memory") { model.reviewMemory() }
                case .lowStorage:
                    Button(isCompact ? "Review" : "Review Storage") { model.openMainWindow(section: .storage) }
                }
            }
            .controlSize(.small)
        }
    }
}

/// The person paused monitoring: calm, not a warning.
private struct MonitoringPausedNotice: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        NoticeBanner(tone: .calm, title: title, detail: "Nothing is measured or recorded until then. History shows it as a gap.") {
            Button("Resume") { model.resumeMonitoring() }.buttonStyle(.borderedProminent).controlSize(.small)
        }
    }

    private var title: String {
        guard let until = model.monitoringPausedUntil, until != .distantFuture else { return "Paused until you resume" }
        return "Paused until \(until.formatted(date: .omitted, time: .shortened))"
    }
}

/// macOS stopped Pulse for a while; shown until dismissed.
struct SystemPauseNotice: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        if let pause = model.systemPause {
            NoticeBanner(tone: .elevated, title: PauseText.title, detail: PauseText.message(pause) + " " + PauseText.advice) {
                Group {
                    Button("View in History") { model.section = .history }
                    Button("Dismiss") { model.systemPause = nil }
                }
                .controlSize(.small)
            }
        }
    }
}

// MARK: Tiles

private struct VitalTiles: View {
    @Environment(PulseModel.self) private var model
    let columns: Int

    var body: some View {
        let system = model.snapshot.system
        let live = model.live
        // Until the first reading there is nothing to show, and a zero would look like a measurement.
        let isReady = model.snapshot.date != .distantPast
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: PulseSpacing.medium), count: columns),
                  spacing: PulseSpacing.medium) {
            let cpuSeries = live.map(\.cpu)
            MetricTile(kind: .cpu, value: isReady ? PulseFormat.percent(system.cpu.total) : "—",
                       detail: isReady ? "User \(PulseFormat.percent(system.cpu.user)) · System \(PulseFormat.percent(system.cpu.system))" : "Measuring…",
                       status: isReady ? StatusLevel(systemCPU: system.cpu.total) : nil,
                       series: cpuSeries, seriesMaximum: Sparkline.scale(for: cpuSeries, floor: 30, ceiling: 100))

            MetricTile(kind: .memory, value: isReady ? PulseFormat.bytes(system.memory.used) : "—",
                       detail: isReady ? "of \(PulseFormat.bytes(system.memory.total)) · Swap \(PulseFormat.bytes(system.memory.swapUsed))" : "Measuring…",
                       status: isReady ? StatusLevel(pressure: system.memory.pressure) : nil) {
                MemoryCompositionBar(memory: system.memory, height: 10)
            }

            // The whole Mac when the battery's power meter is available, otherwise macOS's app estimates.
            let energySeries = system.power != nil ? live.compactMap(\.power) : live.map(\.energy)
            MetricTile(kind: .energy, value: isReady ? PulseFormat.power(system.power ?? live.last?.energy ?? 0) : "—",
                       detail: isReady ? energyDetail(system) : "Measuring…") {
                Sparkline(values: energySeries, color: MetricKind.energy.color,
                          maximum: Sparkline.scale(for: energySeries, floor: 1, ceiling: .infinity))
            }

            MetricTile(kind: .disk, value: system.disk.map { "\(PulseFormat.space($0.free)) free" } ?? "—",
                       detail: system.disk.map { "of \(PulseFormat.space($0.total))" } ?? "Measuring…",
                       status: system.disk.map { StatusLevel(diskFreeFraction: $0.freeFraction) }, statusText: "Low space") {
                UsageBar(fraction: system.disk.map { 1 - $0.freeFraction } ?? 0, color: MetricKind.disk.color, height: 10)
            }
        }
    }

    private func energyDetail(_ system: SystemStats) -> String {
        let source = system.power != nil ? "Whole Mac" : "Apps"
        guard let battery = system.battery else { return "\(source) · Temperature \(system.thermal.label.lowercased())" }
        let level = "\(Int((battery.level * 100).rounded()))%"
        if battery.isCharging { return "\(source) · \(level) charging" }
        if battery.isOnACPower { return "\(source) · \(level) plugged in" }
        if let minutes = battery.minutesRemaining { return "\(source) · \(level) · \(PulseFormat.duration(TimeInterval(minutes * 60)))" }
        return "\(source) · \(level) on battery"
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
                SectionHeader("Top apps", subtitle: "Open apps and services. Click one to inspect it.") {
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
            .frame(maxHeight: .infinity, alignment: .top)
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

    private var showsQuit: Bool { hovering && app.isControllable }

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
            // Quit takes the second number's place while pointing at the row, so nothing moves and the
            // numbers line up with the edge of the card.
            Text(metric == .memory ? PulseFormat.percent(app.cpuPercent) : PulseFormat.bytes(app.memoryBytes))
                .font(PulseType.metricInline)
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
                .opacity(showsQuit ? 0 : 1)
                .overlay(alignment: .trailing) {
                    if showsQuit {
                        Button("Quit…") { model.requestQuit(.app(app)) }
                            .controlSize(.small)
                            .help("Quit \(app.name)")
                            .accessibilityHidden(true)
                    }
                }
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
                        fact("Battery", "\(Int((battery.level * 100).rounded()))%" + (battery.isCharging ? " · Charging" : battery.isOnACPower ? " · Plugged in" : " · On battery"))
                    }
                    fact("Uptime", PulseFormat.duration(system.uptime))
                    fact("Processes", "\(system.processCount.formatted()) · \(system.threadCount.formatted()) threads")
                }
                Divider()
                Text("CPU cores").font(PulseType.sectionLabel).foregroundStyle(.secondary)
                CoreClusterView(cpu: system.cpu)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func fact(_ title: String, _ value: String, level: StatusLevel? = nil) -> some View {
        HStack(spacing: PulseSpacing.xs) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: PulseSpacing.small)
            if let level, level != .normal {
                Image(systemName: level.symbol).foregroundStyle(level.color).font(PulseType.caption)
            }
            Text(model.snapshot.date == .distantPast ? "—" : value).monospacedDigit().lineLimit(1)
        }
        .font(PulseType.detail)
        .accessibilityElement(children: .combine)
    }
}
