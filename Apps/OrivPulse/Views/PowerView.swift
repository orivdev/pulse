import PulseCore
import PulseDesign
import PulseStore
import SwiftUI

/// Power: what the Mac draws now and over time, which apps use the most energy, what is keeping
/// the Mac awake, and the battery's condition.
struct PowerView: View {
    @Environment(PulseModel.self) private var model
    @State private var range: HistoryView.Range = .day
    @State private var hasChosenRange = false
    @State private var series: [SystemPoint] = []
    @State private var apps: [AppUsageSummary] = []
    @State private var assertions: [SleepAssertion] = []
    @State private var loaded = false
    @State private var loadedAt = Date()

    var body: some View {
        let system = model.snapshot.system
        // Macs with a battery have a power meter; others only have macOS's per-app estimates.
        let isMeasured = system.power != nil || series.contains { $0.power != nil }
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.xl) {
                PowerSummary(system: system, series: series, apps: apps, isMeasured: isMeasured, range: range)

                // Its own view with data-only inputs, so the charts only redraw when history changes,
                // not with every live sample.
                PowerHistoryCharts(series: series, isMeasured: isMeasured, hasBattery: system.battery != nil,
                                   domain: loadedAt.addingTimeInterval(-range.seconds)...loadedAt, loaded: loaded)
                    .equatable()

                HStack(alignment: .top, spacing: PulseSpacing.medium) {
                    PulseCard {
                        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                            SectionHeader("Using the most power now", subtitle: "Estimated by macOS")
                            let now = RankMetric.energy.top(model.snapshot.apps.filter { $0.energyRate >= 0.001 }, limit: 6)
                            if now.isEmpty {
                                Text("No app is using noticeable power right now.")
                                    .font(PulseType.detail).foregroundStyle(.secondary)
                            } else {
                                AppRankingList(apps: now, metric: .energy)
                            }
                        }
                    }
                    PulseCard {
                        KeepingAwakeList(assertions: assertions)
                    }
                }

                PulseCard {
                    VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                        SectionHeader("Energy used by apps",
                                      subtitle: "Estimated by macOS for the last \(range.title.lowercased()). The display and other hardware aren't counted, so apps add up to less than the whole Mac.")
                        EnergyUseList(rows: apps)
                    }
                }

                if let health = system.batteryHealth {
                    BatteryHealthCard(health: health, battery: system.battery)
                }
            }
            .padding(PulseSpacing.xl)
            .frame(maxWidth: PulseLayout.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Power")
        .navigationSubtitle(isMeasured ? "Measured by the battery's power meter" : "Estimated by macOS")
        .toolbar {
            ToolbarItem {
                Picker("Range", selection: Binding(get: { range }, set: { range = $0; hasChosenRange = true })) {
                    ForEach(HistoryView.Range.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
        .task(id: "\(range.rawValue)-\(model.historyRevision)") { await load() }
        // A quick call to macOS's power manager; refreshed with each on-screen sample.
        .task(id: model.snapshot.date) { assertions = SleepAssertions.current() }
    }

    private func load() async {
        guard let store = model.store else { loaded = true; return }
        if !hasChosenRange, !loaded {
            let day = (try? await store.systemSeries(HistoryView.Range.day.interval)) ?? []
            if day.count < 90 { range = .hour }
        }
        let interval = range.interval
        loadedAt = interval.end
        series = (try? await store.systemSeries(interval)) ?? []
        apps = (try? await store.topApps(interval, limit: 12, by: .energy))?.filter { $0.energyWattHours >= 0.001 } ?? []
        loaded = true
    }
}

/// Mac power and battery level over the range.
private struct PowerHistoryCharts: View, @MainActor Equatable {
    let series: [SystemPoint]
    let isMeasured: Bool
    let hasBattery: Bool
    let domain: ClosedRange<Date>
    let loaded: Bool
    @State private var selection: Date?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.series == rhs.series && lhs.isMeasured == rhs.isMeasured && lhs.hasBattery == rhs.hasBattery
            && lhs.domain == rhs.domain && lhs.loaded == rhs.loaded
    }

    var body: some View {
        let points = series.compactMap { point -> TimelinePoint? in
            isMeasured ? point.power.map { TimelinePoint(date: point.date, value: $0, peak: point.powerMax) }
                       : TimelinePoint(date: point.date, value: point.appPower)
        }
        PulseCard {
            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                SectionHeader(isMeasured ? "Mac power" : "App power",
                              subtitle: isMeasured
                                  ? "The whole Mac, including the display, measured by the battery's power meter. Average each minute."
                                  : "The total macOS estimates for apps. This Mac has no power meter Pulse can read.")
                if loaded && points.isEmpty {
                    Text("Power history appears after Pulse has run for a minute.")
                        .font(PulseType.detail).foregroundStyle(.secondary)
                } else {
                    TimelineChart(points: points, kind: .energy, domain: domain, selection: $selection) { PulseFormat.power($0) }
                        .frame(height: 170)
                }
            }
        }
        if hasBattery, series.contains(where: { $0.batteryLevel != nil }) {
            PulseCard {
                VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                    SectionHeader("Battery level")
                    TimelineChart(points: series.compactMap { point in
                        point.batteryLevel.map { TimelinePoint(date: point.date, value: $0 * 100) }
                    }, kind: .energy, domain: domain, yMaximum: 100, selection: $selection) { "\(Int($0.rounded()))%" }
                        .frame(height: 110)
                }
            }
        }
    }
}

/// Power now, the average and the energy used over the range, and the battery's state.
private struct PowerSummary: View {
    @Environment(PulseModel.self) private var model
    let system: SystemStats
    let series: [SystemPoint]
    let apps: [AppUsageSummary]
    let isMeasured: Bool
    let range: HistoryView.Range

    var body: some View {
        let now = system.power ?? model.live.last?.energy ?? 0
        let minutes = series.reduce(0) { $0 + (isMeasured ? $1.powerMinutes : 1) }
        let wattHours = isMeasured
            ? series.reduce(0) { $0 + ($1.power ?? 0) * Double($1.powerMinutes) / 60 }
            : apps.reduce(0) { $0 + $1.energyWattHours }
        HStack(spacing: PulseSpacing.xl) {
            item(isMeasured ? "Mac power now" : "App power now", PulseFormat.power(now))
                .help(isMeasured ? "The battery's power meter updates about once a minute." : "macOS's estimate for all apps.")
            if minutes > 0 {
                item("Average", PulseFormat.power(isMeasured ? wattHours * 60 / Double(minutes)
                                                             : series.reduce(0) { $0 + $1.appPower } / Double(series.count)))
                item("Energy used", PulseFormat.energy(wattHours))
                    .help("Over the time Pulse recorded in the last \(range.title.lowercased()).")
            }
            if let battery = system.battery {
                item("Battery", batteryText(battery))
            }
            Spacer(minLength: 0)
        }
    }

    private func batteryText(_ battery: BatteryStats) -> String {
        let level = "\(Int((battery.level * 100).rounded()))%"
        if battery.isCharging { return "\(level) · Charging" }
        if battery.isOnACPower { return "\(level) · Plugged in" }
        if let minutes = battery.minutesRemaining { return "\(level) · \(PulseFormat.duration(TimeInterval(minutes * 60))) left" }
        return "\(level) · On battery"
    }

    private func item(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
            Text(title).font(PulseType.sectionLabel).foregroundStyle(.secondary)
            Text(value).font(PulseType.headline).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Apps and processes that stop the Mac or its display from sleeping, one row per app.
private struct KeepingAwakeList: View {
    @Environment(PulseModel.self) private var model
    let assertions: [SleepAssertion]

    private struct Holder: Identifiable {
        let id: String
        let name: String
        let app: AppSample?
        let kind: ProcessKind
        var keepsDisplayOn = false
        var reasons: [String] = []
        var via: String?
        var since: Date?
    }

    private var holders: [Holder] {
        let processes = Dictionary(model.snapshot.processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [String: Holder] = [:]
        var order: [String] = []
        for assertion in assertions {
            let process = processes[assertion.pid]
            let app = process.flatMap { model.app(forKey: $0.appKey) }
            let key = app?.key ?? "pid:\(assertion.pid)"
            var holder = result[key] ?? Holder(id: key, name: app?.name ?? process?.name ?? assertion.processName,
                                               app: app, kind: app?.kind ?? process?.kind ?? .background)
            if result[key] == nil { order.append(key) }
            holder.keepsDisplayOn = holder.keepsDisplayOn || assertion.preventsDisplaySleep
            if !assertion.name.isEmpty, !holder.reasons.contains(assertion.name) { holder.reasons.append(assertion.name) }
            holder.via = holder.via ?? assertion.viaProcess
            holder.since = [holder.since, assertion.since].compactMap { $0 }.min()
            result[key] = holder
        }
        return order.compactMap { result[$0] }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
            SectionHeader("Keeping your Mac awake", subtitle: "Apps that stop your Mac or its display from sleeping")
            let holders = holders
            if holders.isEmpty {
                Label("Nothing is stopping your Mac from sleeping.", systemImage: "moon.zzz")
                    .font(PulseType.detail).foregroundStyle(.secondary)
            } else {
                ForEach(holders) { holder in
                    HStack(alignment: .top, spacing: PulseSpacing.small) {
                        AppIconView(bundlePath: holder.app?.bundlePath, kind: holder.kind)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(holder.name).lineLimit(1)
                            Text(summary(holder)).font(PulseType.caption).foregroundStyle(.secondary).lineLimit(1)
                            if !holder.reasons.isEmpty {
                                Text(holder.reasons.joined(separator: ", "))
                                    .font(PulseType.caption).foregroundStyle(.tertiary)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { if let app = holder.app { model.showApp(app.key) } }
                    .help(holder.reasons.joined(separator: "\n"))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func summary(_ holder: Holder) -> String {
        var parts = [holder.keepsDisplayOn ? "Keeps the display on" : "Keeps the Mac awake"]
        if let since = holder.since { parts.append("for \(PulseFormat.duration(Date().timeIntervalSince(since)))") }
        if let via = holder.via { parts.append("via \(via)") }
        return parts.joined(separator: " ")
    }
}

/// Apps ranked by energy used over the range, with their average power while running.
private struct EnergyUseList: View {
    @Environment(PulseModel.self) private var model
    let rows: [AppUsageSummary]

    var body: some View {
        if rows.isEmpty {
            Text("No app energy recorded yet.").font(PulseType.detail).foregroundStyle(.secondary)
        } else {
            let top = max(rows.first?.energyWattHours ?? 1, 0.0001)
            VStack(spacing: PulseSpacing.xs) {
                ForEach(rows) { row in
                    HStack(spacing: PulseSpacing.small) {
                        AppIconView(bundlePath: row.bundlePath, kind: row.kind)
                        Text(row.name).lineLimit(1)
                        Spacer(minLength: PulseSpacing.small)
                        UsageBar(fraction: row.energyWattHours / top, color: MetricKind.energy.color)
                            .frame(width: PulseLayout.inlineBarWidth)
                        Text(PulseFormat.energy(row.energyWattHours)).font(PulseType.metricInline)
                            .frame(width: 72, alignment: .trailing)
                        Text(PulseFormat.power(row.energyAverage)).font(PulseType.metricInline)
                            .foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
                            .help("Average power while it was running")
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { model.showApp(row.appKey) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                }
            }
        }
    }
}

private struct BatteryHealthCard: View {
    let health: BatteryHealth
    let battery: BatteryStats?

    var body: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                SectionHeader("Battery health")
                VStack(spacing: PulseSpacing.small) {
                    if let capacity = health.maximumCapacity {
                        // macOS recommends service below 80%.
                        fact("Maximum capacity", "\(Int(capacity * 100))%", level: capacity < 0.8 ? .elevated : nil)
                    }
                    if let cycles = health.cycleCount { fact("Charge cycles", cycles.formatted()) }
                    if let temperature = health.temperatureCelsius {
                        fact("Temperature", Measurement(value: temperature, unit: UnitTemperature.celsius)
                            .formatted(.measurement(width: .abbreviated, usage: .weather)))
                    }
                    if battery?.isOnACPower == true, let name = health.adapterName ?? health.adapterWatts.map({ "\($0) W adapter" }) {
                        fact("Charger", name)
                    }
                }
            }
        }
    }

    private func fact(_ title: String, _ value: String, level: StatusLevel? = nil) -> some View {
        HStack(spacing: PulseSpacing.xs) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: PulseSpacing.small)
            if let level {
                Image(systemName: level.symbol).foregroundStyle(level.color).font(PulseType.caption)
            }
            Text(value).monospacedDigit().lineLimit(1)
        }
        .font(PulseType.detail)
        .accessibilityElement(children: .combine)
    }
}
