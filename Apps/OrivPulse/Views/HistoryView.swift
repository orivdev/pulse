import PulseCore
import PulseDesign
import PulseStore
import SwiftUI
import UniformTypeIdentifiers

/// The last hour to 30 days: system charts, "what caused this spike?", top apps and past alerts.
struct HistoryView: View {
    @Environment(PulseModel.self) private var model
    @State private var range: HistoryRange = .launch ?? .day
    @State private var hasChosenRange = HistoryRange.launch != nil
    @State private var system: [SystemPoint] = []
    @State private var topApps: [AppUsageSummary] = []
    @State private var events: [StoredEvent] = []
    @State private var selection: Date?
    @State private var momentApps: [AppUsageSummary] = []
    @State private var loaded = false
    @State private var showMoment = true
    @State private var exportDocument: ExportDocument?

    var body: some View {
        let interval = range.interval
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.xl) {
                if loaded && system.isEmpty {
                    PulseEmptyState("No History Yet", symbol: "clock", message: emptyMessage)
                        .frame(height: 320)
                } else {
                    SummaryStrip(system: system, range: range)
                    PulseCard {
                        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                            SectionHeader("CPU", subtitle: "\(range.averageCaption). Click a moment to see which apps were responsible.")
                            TimelineChart(points: system.map { TimelinePoint(date: $0.date, value: $0.cpuAverage, peak: $0.cpuMax) },
                                          kind: .cpu, domain: interval.start...interval.end, yMaximum: 100,
                                          selection: $selection) { PulseFormat.percent($0) }
                                .frame(height: 170)
                        }
                    }
                    PulseCard {
                        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                            SectionHeader("Memory used", subtitle: memorySubtitle)
                            TimelineChart(points: system.map { TimelinePoint(date: $0.date, value: $0.memoryUsed / PulseFormat.bytesPerGigabyte) },
                                          kind: .memory, domain: interval.start...interval.end,
                                          yMaximum: (system.map(\.memoryTotal).max() ?? 0) / PulseFormat.bytesPerGigabyte,
                                          selection: $selection) { PulseFormat.gigabytes($0) }
                                .frame(height: 150)
                        }
                    }
                    if hasPower {
                        let measured = system.contains { $0.power != nil }
                        PulseCard {
                            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                                SectionHeader(measured ? "Mac power" : "App power",
                                              subtitle: measured ? "\(range.averageCaption), measured by the battery's power meter"
                                                                 : "\(range.averageCaption), estimated by macOS for all apps")
                                TimelineChart(points: system.compactMap { point in
                                    measured ? point.power.map { TimelinePoint(date: point.date, value: $0, peak: point.powerMax) }
                                             : TimelinePoint(date: point.date, value: point.appPower)
                                }, kind: .energy, domain: interval.start...interval.end,
                                selection: $selection) { PulseFormat.power($0) }
                                    .frame(height: 150)
                            }
                        }
                    }
                    PulseCard {
                        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                            SectionHeader("Top apps", subtitle: "In \(range.phrase). Click an app to open it in Activity.")
                            UsageTable(rows: topApps)
                        }
                    }
                    if !events.isEmpty {
                        PulseCard {
                            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                                SectionHeader("Alerts")
                                ForEach(events) { event in
                                    HStack(alignment: .firstTextBaseline) {
                                        Image(systemName: StatusLevel.elevated.symbol).foregroundStyle(StatusLevel.elevated.color)
                                        VStack(alignment: .leading, spacing: 0) {
                                            Text(event.title).font(PulseType.bodyEmphasized)
                                            Text(event.message).font(PulseType.detail).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(range.moment(event.date))
                                            .font(PulseType.detail).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(PulseSpacing.xl)
            .frame(maxWidth: PulseLayout.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("History")
        .navigationSubtitle("Stored only on this Mac")
        .toolbar {
            ToolbarItem {
                HistoryRangePicker(range: Binding(get: { range }, set: { range = $0; hasChosenRange = true; selection = nil }))
            }
            ToolbarSpacer(.fixed)
            ToolbarItem {
                Menu("Export", systemImage: "square.and.arrow.up") {
                    Button("CSV…") {
                        Task {
                            if let csv = try? await model.store?.exportCSV(range.interval) {
                                exportDocument = ExportDocument(data: Data(csv.utf8), type: .commaSeparatedText)
                            }
                        }
                    }
                    Button("JSON…") {
                        Task {
                            if let json = try? await model.store?.exportJSON(range.interval) {
                                exportDocument = ExportDocument(data: json, type: .json)
                            }
                        }
                    }
                }
                .disabled(system.isEmpty)
                .help("Export this range as CSV (per app) or JSON (per app and whole Mac), \(range.isHourly ? "one row per hour" : "one row per minute")")
            }
            ToolbarItem {
                Button("Moment", systemImage: "sidebar.trailing") { showMoment.toggle() }
                    .help(showMoment ? "Hide the moment inspector" : "Show the moment inspector")
            }
        }
        .inspector(isPresented: $showMoment) {
            MomentInspector(point: selectedPoint, range: range, apps: momentApps)
                .inspectorColumnWidth(min: 260, ideal: 300, max: 400)
                .environment(model)
        }
        .fileExporter(isPresented: Binding(get: { exportDocument != nil }, set: { if !$0 { exportDocument = nil } }),
                      document: exportDocument, contentType: exportDocument?.type ?? .commaSeparatedText,
                      defaultFilename: "Oriv Pulse History \(Date().formatted(.iso8601.year().month().day()))") { _ in }
        .task(id: "\(range.rawValue)-\(model.historyRevision)") { await load() }
        .task(id: selectedPoint?.date) { await loadMoment() }
    }

    /// The recorded minute or hour nearest to the click, so the charts, the inspector and the app list agree.
    private var selectedPoint: SystemPoint? {
        guard let selection else { return nil }
        return system.min { abs($0.date.timeIntervalSince(selection)) < abs($1.date.timeIntervalSince(selection)) }
    }

    private var emptyMessage: String {
        if !model.settings.recordHistory { return "Recording history is turned off in Settings ▸ Privacy." }
        return range.isHourly
            ? "Hourly summaries appear once Pulse has run past the end of an hour."
            : "Pulse records a summary every minute while it runs. Check back in a few minutes."
    }

    private var hasPower: Bool { system.contains { $0.power != nil || $0.appPower > 0 } }

    private var memorySubtitle: String {
        guard let total = system.last?.memoryTotal, total > 0 else { return range.averageCaption }
        let peak = system.map(\.memoryUsed).max() ?? 0
        return "Peak \(PulseFormat.bytes(peak)) of \(PulseFormat.bytes(total))"
    }

    private func load() async {
        guard let store = model.store else { loaded = true; return }
        // With little history, start on 1 hour so the charts show a readable curve, not a sliver.
        if !hasChosenRange, !loaded {
            let day = (try? await store.systemSeries(HistoryRange.day.interval)) ?? []
            if day.count < 90 { range = .hour }
        }
        let interval = range.interval
        system = (try? await store.systemSeries(interval)) ?? []
        topApps = (try? await store.topApps(interval, limit: 25)) ?? []
        events = (try? await store.events(interval)) ?? []
        loaded = true
    }

    private func loadMoment() async {
        guard let date = selectedPoint?.date, let store = model.store else { momentApps = []; return }
        momentApps = (try? await store.appsAt(date, hourly: range.isHourly)) ?? []
    }
}

/// Averages and peaks for the range, and how much of it was actually recorded.
private struct SummaryStrip: View {
    let system: [SystemPoint]
    let range: HistoryRange

    var body: some View {
        let minutes = system.reduce(0) { $0 + $1.minutes }
        let average = minutes == 0 ? 0 : system.reduce(0) { $0 + $1.cpuAverage * Double($1.minutes) } / Double(minutes)
        let peak = system.max { $0.cpuMax < $1.cpuMax }
        let memoryPeak = system.map(\.memoryUsed).max() ?? 0
        let recorded = TimeInterval(minutes * 60)
        HStack(spacing: PulseSpacing.xl) {
            item("Average CPU", PulseFormat.percent(average))
            item("Peak CPU", peak.map { "\(PulseFormat.percent($0.cpuMax)) \(range.isHourly ? "on" : "at") \(range.moment($0.date))" } ?? "—")
            item("Peak memory", PulseFormat.bytes(memoryPeak))
            if system.contains(where: { $0.power != nil }) {
                item("Energy used", PulseFormat.energy(system.reduce(0) { $0 + ($1.power ?? 0) * Double($1.powerMinutes) / 60 }))
                    .help("The whole Mac, measured by the battery's power meter.")
            }
            item("Recorded", "\(PulseFormat.duration(recorded)) of \(range.title.lowercased())")
                .help("Pulse records while it's running and your Mac is awake. Shaded areas on the charts weren't recorded.")
            Spacer(minLength: 0)
        }
    }

    private func item(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
            Text(title).font(PulseType.sectionLabel).foregroundStyle(.secondary)
            Text(value).font(PulseType.headline).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// "What caused this?": the selected minute (or hour) and the apps using the most CPU in it.
/// Lives in an inspector, so selecting a moment never moves the charts.
private struct MomentInspector: View {
    @Environment(PulseModel.self) private var model
    let point: SystemPoint?
    let range: HistoryRange
    let apps: [AppUsageSummary]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                if let point {
                    Text(range.moment(point.date)).font(PulseType.title)
                    if range.isHourly {
                        Text("The hour from \(point.date.formatted(date: .omitted, time: .shortened)), \(point.minutes) minutes recorded")
                            .font(PulseType.caption).foregroundStyle(.secondary)
                    }
                    Text("CPU \(PulseFormat.percent(point.cpuAverage)) · peak \(PulseFormat.percent(point.cpuMax))")
                        .font(PulseType.detail).monospacedDigit()
                    Text("Memory \(PulseFormat.bytes(point.memoryUsed))")
                        .font(PulseType.detail).foregroundStyle(.secondary).monospacedDigit()
                    if let power = point.power {
                        Text("Power \(PulseFormat.power(power))")
                            .font(PulseType.detail).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Divider()
                    Text("Apps using the most CPU").font(PulseType.sectionLabel).foregroundStyle(.secondary)
                    if apps.isEmpty {
                        Text("No app activity was recorded in this \(range.isHourly ? "hour" : "minute").").font(PulseType.detail).foregroundStyle(.secondary)
                    } else {
                        ForEach(apps) { app in
                            HStack(alignment: .top, spacing: PulseSpacing.small) {
                                HistoryAppIcon(bundlePath: app.bundlePath, kind: app.kind)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(app.name).lineLimit(1)
                                    Text("avg \(PulseFormat.percent(app.cpuAverageWhileActive)) · peak \(PulseFormat.percent(app.cpuMax)) · \(PulseFormat.bytes(app.memoryAverage))")
                                        .font(PulseType.caption).foregroundStyle(.secondary).monospacedDigit()
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { model.showApp(app.appKey) }
                            .accessibilityAddTraits(.isButton)
                        }
                    }
                } else {
                    PulseEmptyState("Pick a Moment", symbol: "cursorarrow.click",
                                    message: "Click any point on a chart to see which apps were busy in that \(range.isHourly ? "hour" : "minute").")
                        .frame(height: 220)
                }
            }
            .padding(PulseSpacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Top apps for the range, sortable by any column. Rows open the app in Activity.
private struct UsageTable: View {
    enum Column: String, CaseIterable {
        case name, cpuTime, average, peak, memory, memoryPeak, energy, active
        var title: String {
            switch self {
            case .name: "App"
            case .cpuTime: "CPU time"
            case .average: "Avg CPU"
            case .peak: "Peak CPU"
            case .memory: "Avg memory"
            case .memoryPeak: "Peak memory"
            case .energy: "Energy"
            case .active: "Active"
            }
        }
    }

    @Environment(PulseModel.self) private var model
    let rows: [AppUsageSummary]
    @State private var sort: Column = .cpuTime
    @State private var ascending = false

    private var sorted: [AppUsageSummary] {
        let ordered = rows.sorted { lhs, rhs in
            switch sort {
            case .name: lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .cpuTime: lhs.cpuSeconds < rhs.cpuSeconds
            case .average: lhs.cpuAverageWhileActive < rhs.cpuAverageWhileActive
            case .peak: lhs.cpuMax < rhs.cpuMax
            case .memory: lhs.memoryAverage < rhs.memoryAverage
            case .memoryPeak: lhs.memoryMax < rhs.memoryMax
            case .energy: lhs.energyWattHours < rhs.energyWattHours
            case .active: lhs.activeMinutes < rhs.activeMinutes
            }
        }
        return ascending ? ordered : ordered.reversed()
    }

    var body: some View {
        if rows.isEmpty {
            Text("No app usage recorded yet.").font(PulseType.detail).foregroundStyle(.secondary)
        } else {
            let duplicateNames = Set(Dictionary(grouping: rows, by: \.name).filter { $0.value.count > 1 }.keys)
            Grid(alignment: .leading, horizontalSpacing: PulseSpacing.large, verticalSpacing: PulseSpacing.small) {
                GridRow {
                    ForEach(Column.allCases, id: \.self) { column in
                        Button {
                            if sort == column { ascending.toggle() } else { sort = column; ascending = column == .name }
                        } label: {
                            HStack(spacing: 2) {
                                Text(column.title)
                                if sort == column {
                                    Image(systemName: ascending ? "chevron.up" : "chevron.down").font(PulseType.badge)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .gridColumnAlignment(column == .name ? .leading : .trailing)
                        .accessibilityAddTraits(sort == column ? .isSelected : [])
                    }
                }
                .font(PulseType.sectionLabel)
                .foregroundStyle(.secondary)
                Divider()
                ForEach(sorted) { row in
                    GridRow {
                        HStack(spacing: PulseSpacing.small) {
                            HistoryAppIcon(bundlePath: row.bundlePath, kind: row.kind)
                            Text(row.name).lineLimit(1)
                            if duplicateNames.contains(row.name), let bundleID = row.bundleID {
                                Text(bundleID).font(PulseType.caption).foregroundStyle(.tertiary).lineLimit(1)
                            }
                        }
                        Text(PulseFormat.cpuTime(row.cpuSeconds))
                        Text(PulseFormat.percent(row.cpuAverageWhileActive))
                        Text(PulseFormat.percent(row.cpuMax))
                        Text(PulseFormat.bytes(row.memoryAverage))
                        Text(PulseFormat.bytes(row.memoryMax))
                        Text(PulseFormat.energy(row.energyWattHours))
                        Text(PulseFormat.duration(TimeInterval(row.activeMinutes * 60)))
                    }
                    .font(PulseType.detail.monospacedDigit())
                    .contentShape(Rectangle())
                    .onTapGesture { model.showApp(row.appKey) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                }
            }
        }
    }
}

private struct HistoryAppIcon: View {
    let bundlePath: String?
    let kind: ProcessKind
    var body: some View { AppIconView(bundlePath: bundlePath, kind: kind, size: 18) }
}

/// A finished export (CSV or JSON) handed to the save panel.
struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText, .json]
    var data: Data
    var type: UTType

    init(data: Data, type: UTType) {
        self.data = data
        self.type = type
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
        type = configuration.contentType
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
