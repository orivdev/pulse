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
    @State private var isNarrow = false
    /// The Power section already has this chart, so History shows it only when asked.
    @AppStorage("historyShowsPower") private var showsPower = false

    var body: some View {
        let interval = range.interval
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.xl) {
                if loaded && system.isEmpty {
                    PulseEmptyState("No History Yet", symbol: "clock", message: emptyMessage)
                        .frame(height: 320)
                } else {
                    SummaryStrip(system: system, range: range, isNarrow: isNarrow) { selection = $0; showMoment = true }
                    PulseCard {
                        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                            SectionHeader("CPU", subtitle: "\(range.averageCaption). Click a moment to see which apps were responsible.") {
                                HStack(spacing: PulseSpacing.medium) {
                                    GapLegend()
                                    if hasPower {
                                        Picker("Charts", selection: $showsPower) {
                                            Text("CPU & Memory").tag(false)
                                            Text("+ Power").tag(true)
                                        }
                                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                                        .help("Also show the power chart")
                                    }
                                }
                            }
                            TimelineChart(points: system.map { TimelinePoint(date: $0.date, value: $0.cpuAverage, peak: $0.cpuMax) },
                                          kind: .cpu, domain: interval.start...interval.end, yMaximum: 100,
                                          selection: $selection) { PulseFormat.percent($0) }
                                .frame(height: 148)
                        }
                    }
                    PulseCard {
                        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                            SectionHeader("Memory used", subtitle: memorySubtitle)
                            TimelineChart(points: system.map { TimelinePoint(date: $0.date, value: $0.memoryUsed / PulseFormat.bytesPerGigabyte) },
                                          kind: .memory, domain: interval.start...interval.end,
                                          yMaximum: memoryTotal, yAxisValues: memoryTicks,
                                          selection: $selection) { PulseFormat.gigabytes($0) }
                                .frame(height: 132)
                        }
                    }
                    if hasPower, showsPower {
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
                                selection: $selection,
                                axisFormat: PulseFormat.powerTick) { PulseFormat.power($0) }
                                    .frame(height: 132)
                            }
                        }
                    }
                    PulseCard {
                        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                            SectionHeader("Top apps", subtitle: "In \(range.phrase). Click an app to open it in Activity.")
                            UsageTable(rows: topApps, isNarrow: isNarrow)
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
        .isNarrower(than: PulseLayout.compactBreakpoint, $isNarrow)
        .navigationTitle("History")
        #if DEBUG
        .onChange(of: model.selectsForCapture) { _, isOn in selection = isOn ? system.max { $0.cpuMax < $1.cpuMax }?.date : nil }
        #endif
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
                Button("Inspector", systemImage: "sidebar.trailing") { showMoment.toggle() }
                    .keyboardShortcut("i", modifiers: .command)
                    .disabled(selectedPoint == nil)
                    .help(selectedPoint == nil ? "Click a chart to see what was busy at that moment"
                                               : showMoment ? "Hide Inspector (⌘I)" : "Show Inspector (⌘I)")
            }
        }
        // Open only while a moment is selected, so the charts have the whole window until then.
        .inspector(isPresented: Binding { showMoment && selectedPoint != nil } set: { if selectedPoint != nil { showMoment = $0 } }) {
            Group {
                if let point = selectedPoint {
                    MomentInspector(point: point, range: range, apps: momentApps) { selection = nil }
                }
            }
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

    private var memoryTotal: Double { (system.map(\.memoryTotal).max() ?? 0) / PulseFormat.bytesPerGigabyte }

    /// Quarters of the installed memory (0, 4, 8, 12, 16 GB), so the scale ends at the Mac's own total.
    private var memoryTicks: [Double]? {
        guard memoryTotal > 0, memoryTotal.truncatingRemainder(dividingBy: 4) == 0 else { return nil }
        return (0...4).map { memoryTotal / 4 * Double($0) }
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
/// Peak CPU is a button: "what was that?" is the question it raises.
private struct SummaryStrip: View {
    let system: [SystemPoint]
    let range: HistoryRange
    let isNarrow: Bool
    let select: (Date) -> Void

    var body: some View {
        let minutes = system.reduce(0) { $0 + $1.minutes }
        let average = minutes == 0 ? 0 : system.reduce(0) { $0 + $1.cpuAverage * Double($1.minutes) } / Double(minutes)
        let peak = system.max { $0.cpuMax < $1.cpuMax }
        let memoryPeak = system.map(\.memoryUsed).max() ?? 0
        let memoryTotal = system.map(\.memoryTotal).max() ?? 0
        HStack(spacing: isNarrow ? PulseSpacing.small : PulseSpacing.medium) {
            SummaryMetricTile("Average CPU", value: minutes == 0 ? "—" : PulseFormat.percent(average), subtitle: "Across \(range.title.lowercased())")
            if let peak {
                Button { select(peak.date) } label: {
                    SummaryMetricTile("Peak CPU →", value: PulseFormat.percent(peak.cpuMax), subtitle: isNarrow && range.isHourly
                                          ? peak.date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
                                          : range.moment(peak.date), emphasized: true)
                }
                .buttonStyle(.plain)
                .help("See which apps were busy at the peak")
                .accessibilityHint("Shows the apps that were busy then")
            }
            SummaryMetricTile("Peak memory", value: memoryPeak == 0 ? "—" : PulseFormat.bytes(memoryPeak),
                              subtitle: memoryTotal == 0 ? nil : "of \(PulseFormat.bytes(memoryTotal))")
            if system.contains(where: { $0.power != nil }) {
                SummaryMetricTile("Energy used", value: PulseFormat.energy(system.reduce(0) { $0 + ($1.power ?? 0) * Double($1.powerMinutes) / 60 }),
                                  subtitle: "Whole Mac")
                    .help("Measured by the battery's power meter.")
            }
            SummaryMetricTile("Recorded", value: PulseFormat.duration(TimeInterval(minutes * 60)), subtitle: "of \(range.title.lowercased())")
                .help("Pulse records while it's running and your Mac is awake. Shaded areas on the charts weren't recorded.")
        }
    }
}

/// "What caused this?": the selected minute (or hour) and the apps using the most CPU in it.
/// Lives in an inspector, so the charts keep their place while the person picks other moments.
private struct MomentInspector: View {
    let point: SystemPoint
    let range: HistoryRange
    let apps: [AppUsageSummary]
    let clear: () -> Void

    var body: some View {
        let busiest = apps.map(\.cpuAverageWhileActive).max() ?? 0
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                        Text(range.moment(point.date)).font(PulseType.title)
                        Text(range.isHourly ? "One hour, \(point.minutes) minutes of it recorded" : "One minute")
                            .font(PulseType.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: PulseSpacing.small)
                    Button("Clear", action: clear).controlSize(.small).help("Close this moment")
                }
                Grid(horizontalSpacing: PulseSpacing.small, verticalSpacing: PulseSpacing.small) {
                    GridRow {
                        InspectorStat(.cpu, "CPU", PulseFormat.percent(point.cpuAverage), subtitle: "Peak \(PulseFormat.percent(point.cpuMax))")
                        InspectorStat(.memory, "Memory", PulseFormat.bytes(point.memoryUsed), subtitle: "of \(PulseFormat.bytes(point.memoryTotal))")
                    }
                    if let power = point.power {
                        GridRow { InspectorStat(.energy, "Power", PulseFormat.power(power), subtitle: "Whole Mac").gridCellColumns(2) }
                    }
                }
                Divider()
                Text("Apps using the most CPU").font(PulseType.sectionLabel).foregroundStyle(.secondary)
                if apps.isEmpty {
                    Text("No app activity was recorded in this \(range.isHourly ? "hour" : "minute").").font(PulseType.detail).foregroundStyle(.secondary)
                } else {
                    VStack(spacing: PulseSpacing.xxs) {
                        ForEach(apps) { MomentAppRow(app: $0, fraction: busiest > 0 ? $0.cpuAverageWhileActive / busiest : 0) }
                    }
                }
            }
            .padding(PulseSpacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct MomentAppRow: View {
    @Environment(PulseModel.self) private var model
    @State private var hovering = false
    let app: AppUsageSummary
    let fraction: Double

    var body: some View {
        HStack(spacing: PulseSpacing.small) {
            HistoryAppIcon(bundlePath: app.bundlePath, kind: app.kind)
            VStack(alignment: .leading, spacing: 0) {
                Text(app.name).lineLimit(1)
                Text("avg \(PulseFormat.percent(app.cpuAverageWhileActive)) · peak \(PulseFormat.percent(app.cpuMax)) · \(PulseFormat.bytes(app.memoryAverage))")
                    .font(PulseType.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: PulseSpacing.xs)
            UsageBar(fraction: fraction, color: MetricKind.cpu.color).frame(width: 40)
        }
        .padding(PulseSpacing.xs)
        .background(hovering ? Color.primary.opacity(0.05) : .clear, in: RoundedRectangle(cornerRadius: PulseRadius.control, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { model.showApp(app.appKey) }
        .help("Open \(app.name) in Activity")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.showApp(app.appKey) }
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
    let isNarrow: Bool
    @State private var hovered: String?
    @State private var sort: Column = .cpuTime
    @State private var ascending = false

    /// Small windows keep the columns that answer "what used my Mac?".
    private var columns: [Column] {
        isNarrow ? [.name, .cpuTime, .peak, .memoryPeak, .energy] : Column.allCases
    }

    private func value(_ column: Column, _ row: AppUsageSummary) -> String? {
        switch column {
        case .name: row.name
        case .cpuTime: PulseFormat.cpuTime(row.cpuSeconds)
        case .average: PulseFormat.percent(row.cpuAverageWhileActive)
        case .peak: PulseFormat.percent(row.cpuMax)
        case .memory: PulseFormat.bytes(row.memoryAverage)
        case .memoryPeak: PulseFormat.bytes(row.memoryMax)
        case .energy: row.energyWattHours >= 0.001 ? PulseFormat.energy(row.energyWattHours) : nil
        case .active: PulseFormat.duration(TimeInterval(row.activeMinutes * 60))
        }
    }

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
            Grid(alignment: .leading, horizontalSpacing: PulseSpacing.large, verticalSpacing: PulseSpacing.xs) {
                GridRow {
                    ForEach(columns, id: \.self) { column in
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
                        ForEach(columns.dropFirst(), id: \.self) { column in
                            let isSecondary = column == .average || column == .memory || column == .active
                            Text(value(column, row) ?? "—").foregroundStyle(isSecondary || value(column, row) == nil ? .secondary : .primary)
                        }
                    }
                    .font(PulseType.detail.monospacedDigit())
                    .padding(.vertical, PulseSpacing.xxs)
                    // Each cell draws its part of the highlight; the negative padding joins them up.
                    .background(Color.primary.opacity(hovered == row.id ? 0.05 : 0).padding(.horizontal, -PulseSpacing.small))
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hovered = row.id } else if hovered == row.id { hovered = nil }
                    }
                    .onTapGesture { model.showApp(row.appKey) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    Divider()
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
