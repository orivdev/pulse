import PulseCore
import PulseDesign
import PulseStore
import SwiftUI

enum KindFilter: String, CaseIterable, Identifiable {
    case apps, background, system, all
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "Everything"
        case .apps: "Open Apps"
        case .background: "Background"
        case .system: "System"
        }
    }

    func includes(_ kind: ProcessKind) -> Bool {
        switch self {
        case .all: true
        case .apps: kind == .app
        case .background: kind == .background
        case .system: kind == .system
        }
    }
}

/// Activity ▸ Apps: every app with its helpers grouped together, sortable, with an inspector.
struct AppsView: View {
    @Environment(PulseModel.self) private var model
    @State private var search = ""
    @State private var columns: TableColumnCustomization<AppSample> = StoredColumns.load("appsColumns")

    private var rows: [AppSample] {
        model.snapshot.apps
            .filter { model.appFilter.includes($0.kind) }
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || ($0.bundleID ?? "").localizedCaseInsensitiveContains(search) }
            .sorted(using: model.appSortOrder) { $0.name != $1.name ? $0.name < $1.name : $0.key < $1.key }
    }

    var body: some View {
        @Bindable var model = model
        let rows = rows
        let selection = model.selectedAppKey
        Table(rows, selection: $model.selectedAppKey, sortOrder: $model.appSortOrder, columnCustomization: $columns) {
            TableColumn("Name", value: \.name) { app in
                HStack(spacing: PulseSpacing.small) {
                    AppIconView(bundlePath: app.bundlePath, kind: app.kind)
                    Text(app.name).lineLimit(1)
                    if app.processCount > 1 {
                        Text(verbatim: "\(app.processCount)").font(PulseType.badge).foregroundStyle(.tertiary)
                            .help("\(app.processCount) processes")
                    }
                    RestrictionBadge(restriction: app.restriction)
                    if model.settings.alertRules.mutedAppKeys.contains(app.key) {
                        Image(systemName: "bell.slash").font(PulseType.badge).foregroundStyle(.tertiary)
                            .help("Alerts muted")
                    }
                }
            }
            .width(min: 180, ideal: 260)
            .customizationID("name")
            .disabledCustomizationBehavior(.visibility)
            TableColumn("CPU", value: \.cpuPercent) { app in
                HStack(spacing: PulseSpacing.small) {
                    UsageBar(fraction: app.cpuPercent / 100, color: MetricKind.cpu.color).frame(width: 40)
                    Text(PulseFormat.percent(app.cpuPercent)).monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .width(min: 96, ideal: 112)
            .customizationID("cpu")
            TableColumn("Memory", value: \.memoryBytes) { app in
                QuietValue(app.isAccessible || app.memoryBytes > 0 ? PulseFormat.bytes(app.memoryBytes) : nil)
            }
            .width(min: 76, ideal: 90)
            .customizationID("memory")
            TableColumn("Power", value: \.energyRate) { app in
                QuietValue(app.energyRate >= 0.001 ? PulseFormat.power(app.energyRate) : nil, secondary: true)
            }
            .width(min: 60, ideal: 72)
            .customizationID("energy")
            TableColumn("Processes", value: \.processCount) { app in
                QuietValue("\(app.processCount)", secondary: true)
            }
            .width(min: 64, ideal: 72)
            .customizationID("processes")
            TableColumn("Threads", value: \.threadCount) { app in
                QuietValue(app.threadCount > 0 ? "\(app.threadCount)" : nil, secondary: true)
            }
            .width(min: 56, ideal: 64)
            .customizationID("threads")
            .defaultVisibility(.hidden)
            TableColumn("Disk", value: \.diskTotalRate) { app in
                QuietValue(app.diskTotalRate >= 1 ? PulseFormat.rate(app.diskTotalRate) : nil, secondary: true)
            }
            .width(min: 72, ideal: 88)
            .customizationID("disk")
            .defaultVisibility(.hidden)
            TableColumn("Type", value: \.kind.label) { app in
                Text(app.kind.label).foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 84)
            .customizationID("type")
            .defaultVisibility(.hidden)
        }
        .contextMenu(forSelectionType: String.self) { keys in
            if let key = keys.first, let app = model.app(forKey: key) { AppContextMenu(model: model, app: app) }
        } primaryAction: { keys in
            if keys.first != nil { model.showActivityInspector = true }
        }
        .onDeleteCommand {
            if let key = selection, let app = model.app(forKey: key), app.isControllable { model.requestQuit(.app(app)) }
        }
        .onChange(of: columns) { StoredColumns.save(columns, "appsColumns") }
        .searchable(text: $search, placement: .toolbar, prompt: "Search apps")
        .navigationTitle("Activity")
        .navigationSubtitle("\(rows.count) \(model.appFilter == .apps ? "apps open" : "running")")
        .toolbar {
            ToolbarItem { ActivityModePicker() }
            ToolbarSpacer(.fixed)
            ToolbarItem {
                Picker("Show", selection: $model.appFilter) {
                    ForEach(KindFilter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .help("Choose which kinds of app to show")
            }
            ToolbarItem { InspectorButton(hasSelection: selection != nil) }
        }
        .overlay {
            if rows.isEmpty {
                if !search.isEmpty {
                    PulseEmptyState("No Matching Apps", symbol: "magnifyingglass", message: "No app here matches “\(search)”.") {
                        Button("Clear Search") { search = "" }
                    }
                } else {
                    PulseEmptyState(model.snapshot.date == .distantPast ? "Measuring…" : "Nothing Running", symbol: "square.grid.2x2",
                                    message: model.snapshot.date == .distantPast ? "The first reading takes a few seconds." : "No app of this kind is running.")
                }
            }
        }
        .inspector(isPresented: model.inspectorPresented(hasSelection: selection != nil)) {
            Group {
                if let selection { AppDetailView(appKey: selection) }
            }
            .inspectorColumnWidth(min: 300, ideal: PulseLayout.inspectorWidth, max: 460)
            .environment(model)
        }
    }
}

/// A right-aligned table value; missing or negligible readings show as a quiet dash so real
/// readings stand out.
struct QuietValue: View {
    let text: String?
    var secondary = false

    init(_ text: String?, secondary: Bool = false) {
        self.text = text
        self.secondary = secondary
    }

    var body: some View {
        Text(text ?? "—")
            .monospacedDigit()
            .foregroundStyle(text == nil ? .tertiary : secondary ? .secondary : .primary)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// Which table columns are shown and in what order, saved in UserDefaults. Widths aren't: ones chosen in a
/// large window would push the last columns out of a small one.
enum StoredColumns {
    static func load<Row: Identifiable>(_ key: String) -> TableColumnCustomization<Row> {
        guard let text = UserDefaults.standard.string(forKey: key),
              let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)),
              let data = try? JSONSerialization.data(withJSONObject: withoutWidths(object)),
              let columns = try? JSONDecoder().decode(TableColumnCustomization<Row>.self, from: data) else { return .init() }
        return columns
    }

    static func save<Row: Identifiable>(_ columns: TableColumnCustomization<Row>, _ key: String) {
        guard let data = try? JSONEncoder().encode(columns) else { return }
        UserDefaults.standard.set(String(decoding: data, as: UTF8.self), forKey: key)
    }

    private static func withoutWidths(_ object: Any) -> Any {
        if let list = object as? [Any] { return list.map(withoutWidths) }
        guard let fields = object as? [String: Any] else { return object }
        return fields.filter { $0.key != "currentWidth" }.mapValues(withoutWidths)
    }
}

extension AppSample {
    var diskTotalRate: Double { diskReadRate + diskWriteRate }
}

/// Inspector for one app: live numbers, actions, history and its processes.
struct AppDetailView: View {
    @Environment(PulseModel.self) private var model
    let appKey: String
    @State private var history: [AppPoint] = []
    /// When the app was opened in the last 24 hours (regular apps only).
    @State private var launches: [Date] = []
    @State private var metric: RankMetric = .cpu
    @State private var span: HistoryRange = .launch ?? .hour
    @State private var chartSelection: Date?

    var body: some View {
        let app = model.app(forKey: appKey)
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.large) {
                if let app {
                    header(app)
                    actions(app)
                    Grid(horizontalSpacing: PulseSpacing.small, verticalSpacing: PulseSpacing.small) {
                        GridRow {
                            InspectorStat(.cpu, "CPU", PulseFormat.percent(app.cpuPercent))
                            InspectorStat(.memory, "Memory", PulseFormat.bytes(app.memoryBytes))
                        }
                        GridRow {
                            InspectorStat(nil, "CPU time", PulseFormat.cpuTime(app.cpuTime))
                            InspectorStat(.energy, "Power", app.energyRate >= 0.001 ? PulseFormat.power(app.energyRate) : "—")
                        }
                    }
                } else {
                    PulseEmptyState("Not Running", symbol: "moon.zzz",
                                    message: "This app has quit. Its recorded history is still available below.")
                        .frame(height: 160)
                }

                historySection

                if let app {
                    processList(app)
                }
            }
            .padding(PulseSpacing.large)
        }
        .task(id: "\(appKey)-\(model.historyRevision)-\(span.rawValue)") { await loadHistory() }
    }

    private func header(_ app: AppSample) -> some View {
        HStack(spacing: PulseSpacing.medium) {
            AppIconView(bundlePath: app.bundlePath, kind: app.kind, size: 44)
            VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                Text(app.name).font(PulseType.title).lineLimit(2)
                Text(app.bundleID ?? app.kind.label).font(PulseType.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Text("Running for \(PulseFormat.duration(Date().timeIntervalSince(app.launchDate)))")
                    .font(PulseType.caption).foregroundStyle(.secondary)
                if launches.count > 1 {
                    // Several launches in a day often means the app is crashing and being reopened.
                    let often = launches.count >= Self.frequentLaunches
                    Label("Opened \(launches.count) times in the last 24 hours",
                          systemImage: often ? StatusLevel.elevated.symbol : "arrow.clockwise")
                        .font(PulseType.caption)
                        .foregroundStyle(often ? StatusLevel.elevated.color : .secondary)
                        .help(often ? "Apps that reopen this often may be crashing. Check for an update." : "")
                }
            }
        }
    }

    private func actions(_ app: AppSample) -> some View {
        let isMuted = model.settings.alertRules.mutedAppKeys.contains(app.key)
        return HStack(spacing: PulseSpacing.small) {
            Button("Quit…") { model.requestQuit(.app(app)) }
                .disabled(!app.isControllable)
                .help(app.isControllable ? "Quit \(app.name)" : (app.restriction.explanation ?? ""))
            if let path = app.bundlePath {
                Button("Show in Finder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
                .labelStyle(.iconOnly)
                .help("Show in Finder")
            }
            Button(isMuted ? "Unmute Alerts" : "Mute Alerts", systemImage: isMuted ? "bell.slash.fill" : "bell") {
                if isMuted { model.settings.alertRules.mutedAppKeys.remove(app.key) } else { model.mute(appKey: app.key) }
            }
            .labelStyle(.iconOnly)
            .help(isMuted ? "Alerts for this app are muted. Click to unmute." : "Mute alerts for this app")
            Spacer(minLength: 0)
        }
        .controlSize(.regular)
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: PulseSpacing.small) {
            HStack(spacing: PulseSpacing.small) {
                Picker("Metric", selection: $metric) {
                    ForEach(RankMetric.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer(minLength: 0)
                Picker("Range", selection: $span) {
                    ForEach(HistoryRange.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu).labelsHidden().fixedSize()
            }
            if history.isEmpty {
                // The chart's own height, so choosing another range doesn't move what's below.
                Text(span.isHourly ? "Hourly summaries appear once Pulse has run past the end of an hour."
                                   : "History appears after Pulse has recorded this app for a minute.")
                    .font(PulseType.detail).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .padding(PulseSpacing.medium)
                    .frame(maxWidth: .infinity, minHeight: 140)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: PulseRadius.tile, style: .continuous))
            } else {
                let now = Date()
                TimelineChart(
                    points: history.map { point in
                        switch metric {
                        case .cpu: TimelinePoint(date: point.date, value: point.cpuAverage, peak: point.cpuMax)
                        case .memory: TimelinePoint(date: point.date, value: point.memoryAverage / PulseFormat.bytesPerGigabyte,
                                                    peak: point.memoryMax / PulseFormat.bytesPerGigabyte)
                        case .energy: TimelinePoint(date: point.date, value: point.energy)
                        }
                    },
                    kind: metric.kind, domain: now.addingTimeInterval(-span.seconds)...now,
                    selection: $chartSelection,
                    format: { value in
                        switch metric {
                        case .cpu: PulseFormat.percent(value)
                        case .memory: PulseFormat.gigabytes(value)
                        case .energy: PulseFormat.power(value)
                        }
                    })
                    .frame(height: 140)
                if let peak = history.max(by: { $0.cpuMax < $1.cpuMax }) {
                    Text("Peak CPU \(PulseFormat.percent(peak.cpuMax)) \(span.isHourly ? "on" : "at") \(span.moment(peak.date)) · Peak memory \(PulseFormat.bytes(history.map(\.memoryMax).max() ?? 0))")
                        .font(PulseType.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func processList(_ app: AppSample) -> some View {
        VStack(alignment: .leading, spacing: PulseSpacing.small) {
            HStack {
                Text("Processes (\(app.processCount))").font(PulseType.headline)
                Spacer()
                Button("Show in Processes") { model.showProcesses(of: app) }
                    .buttonStyle(.link)
                    .font(PulseType.detail)
            }
            ForEach(model.processes(of: app).prefix(40)) { process in
                AppProcessRow(process: process)
            }
        }
    }

    static let frequentLaunches = 5

    private func loadHistory() async {
        guard let store = model.store else { return }
        let now = Date()
        launches = (try? await store.launches(appKey: appKey, DateInterval(start: now.addingTimeInterval(-86_400), end: now))) ?? []
        history = (try? await store.appSeries(appKey: appKey, DateInterval(start: now.addingTimeInterval(-span.seconds), end: now))) ?? []
    }
}

/// One of the app's processes in its inspector. Quit takes the memory figure's place while pointing at it.
private struct AppProcessRow: View {
    @Environment(PulseModel.self) private var model
    @State private var hovering = false
    let process: ProcessSample

    var body: some View {
        let showsQuit = hovering && process.restriction == .none
        HStack(spacing: PulseSpacing.small) {
            VStack(alignment: .leading, spacing: 0) {
                Text(process.name).font(PulseType.detail).lineLimit(1).truncationMode(.middle)
                Text(verbatim: ([process.detail, process.workingDirectory.map(ProcessDetails.abbreviatingHome),
                                 "PID \(process.pid)"] as [String?]).compactMap { $0 }.joined(separator: " · "))
                    .font(PulseType.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: PulseSpacing.xs)
            Text(process.isAccessible ? PulseFormat.percent(process.cpuPercent) : "—").font(PulseType.metricInline)
                .frame(width: 48, alignment: .trailing)
            Text(process.isAccessible ? PulseFormat.bytes(process.memoryBytes) : "—").font(PulseType.metricInline)
                .foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
                .opacity(showsQuit ? 0 : 1)
                .overlay(alignment: .trailing) {
                    if showsQuit { Button("Quit…") { model.requestQuit(.processes([process])) }.controlSize(.small) }
                }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help(process.path ?? process.name)
        .contextMenu {
            Button("Quit Process…") { model.requestQuit(.processes([process])) }
                .disabled(process.restriction != .none)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Quit") { if process.restriction == .none { model.requestQuit(.processes([process])) } }
    }
}
