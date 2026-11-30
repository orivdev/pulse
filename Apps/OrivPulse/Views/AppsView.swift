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
    @State private var showInspector = true
    @State private var sortOrder = [KeyPathComparator(\AppSample.cpuPercent, order: .reverse)]
    @AppStorage("appsColumns") private var columns = StoredColumns<AppSample>()

    private var rows: [AppSample] {
        model.snapshot.apps
            .filter { model.appFilter.includes($0.kind) }
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || ($0.bundleID ?? "").localizedCaseInsensitiveContains(search) }
            .sorted(using: sortOrder) { $0.name != $1.name ? $0.name < $1.name : $0.key < $1.key }
    }

    var body: some View {
        @Bindable var model = model
        let rows = rows
        let selection = model.selectedAppKey
        Table(rows, selection: $model.selectedAppKey, sortOrder: $sortOrder, columnCustomization: $columns.value) {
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
                    UsageBar(fraction: app.cpuPercent / 100, color: MetricKind.cpu.color).frame(width: 32)
                    Text(PulseFormat.percent(app.cpuPercent)).monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .width(min: 90, ideal: 104)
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
            if keys.first != nil { showInspector = true }
        }
        .onDeleteCommand {
            if let key = selection, let app = model.app(forKey: key), app.isControllable { model.requestQuit(.app(app)) }
        }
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
            ToolbarItem {
                Button("Inspector", systemImage: "sidebar.trailing") { showInspector.toggle() }
                    .help(showInspector ? "Hide Inspector" : "Show Inspector")
            }
        }
        .inspector(isPresented: $showInspector) {
            Group {
                if let selection {
                    AppDetailView(appKey: selection)
                } else {
                    PulseEmptyState("No App Selected", symbol: "square.grid.2x2",
                                    message: "Select an app to see its history and processes.")
                }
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

/// Table column choices, saved in UserDefaults.
struct StoredColumns<Row: Identifiable>: RawRepresentable {
    var value = TableColumnCustomization<Row>()

    init() {}

    init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(TableColumnCustomization<Row>.self, from: data) else { return nil }
        value = decoded
    }

    var rawValue: String {
        (try? JSONEncoder().encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

extension AppSample {
    var diskTotalRate: Double { diskReadRate + diskWriteRate }
}

/// Inspector for one app: live numbers, actions, history and its processes.
struct AppDetailView: View {
    enum Span: String, CaseIterable, Identifiable {
        case hour, day
        var id: String { rawValue }
        var title: String { self == .hour ? "1 Hour" : "24 Hours" }
        var seconds: TimeInterval { self == .hour ? 3600 : 86_400 }
    }

    @Environment(PulseModel.self) private var model
    let appKey: String
    @State private var history: [AppPoint] = []
    /// When the app was opened in the last 24 hours (regular apps only).
    @State private var launches: [Date] = []
    @State private var metric: RankMetric = .cpu
    @State private var span: Span = .hour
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
                            stat(.cpu, "CPU", PulseFormat.percent(app.cpuPercent))
                            stat(.memory, "Memory", PulseFormat.bytes(app.memoryBytes))
                        }
                        GridRow {
                            stat(nil, "CPU time", PulseFormat.cpuTime(app.cpuTime))
                            stat(.energy, "Power", app.energyRate >= 0.001 ? PulseFormat.power(app.energyRate) : "—")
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

    private func stat(_ kind: MetricKind?, _ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
            HStack(spacing: PulseSpacing.xs) {
                if let kind { Circle().fill(kind.color).frame(width: 6, height: 6) }
                Text(title).font(PulseType.sectionLabel).foregroundStyle(.secondary)
            }
            Text(value).font(PulseType.metricMedium).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(PulseSpacing.medium)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: PulseRadius.tile, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: PulseSpacing.small) {
            HStack {
                Text("Usage").font(PulseType.headline)
                Spacer()
                Picker("Metric", selection: $metric) {
                    ForEach(RankMetric.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Picker("Range", selection: $span) {
                ForEach(Span.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            if history.isEmpty {
                Text("History appears after Pulse has recorded this app for a minute.")
                    .font(PulseType.detail).foregroundStyle(.secondary)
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
                    Text("Peak CPU \(PulseFormat.percent(peak.cpuMax)) at \(peak.date.formatted(date: .omitted, time: .shortened)) · Peak memory \(PulseFormat.bytes(history.map(\.memoryMax).max() ?? 0))")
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
                HStack(spacing: PulseSpacing.small) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(process.name).font(PulseType.detail).lineLimit(1).truncationMode(.middle)
                        Text(verbatim: ([process.detail, process.workingDirectory.map(ProcessDetails.abbreviatingHome),
                                         "PID \(process.pid)"] as [String?]).compactMap { $0 }.joined(separator: " · "))
                            .font(PulseType.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Text(PulseFormat.percent(process.cpuPercent)).font(PulseType.metricInline)
                        .frame(width: 48, alignment: .trailing)
                    Text(process.isAccessible ? PulseFormat.bytes(process.memoryBytes) : "—").font(PulseType.metricInline)
                        .foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
                }
                .help(process.path ?? process.name)
                .contextMenu {
                    Button("Quit Process…") { model.requestQuit(.processes([process])) }
                        .disabled(process.restriction != .none)
                }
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
