import PulseCore
import PulseDesign
import PulseStore
import SwiftUI

enum KindFilter: String, CaseIterable, Identifiable {
    case all, apps, background, system
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All"
        case .apps: "Apps"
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

/// Every app with its helpers grouped together, sortable, with an inspector.
struct AppsView: View {
    @Environment(PulseModel.self) private var model
    @State private var search = ""
    @State private var filter: KindFilter = .all
    @State private var showInspector = true
    @State private var sortOrder = [KeyPathComparator(\AppSample.cpuPercent, order: .reverse)]

    private var rows: [AppSample] {
        model.snapshot.apps
            .filter { filter.includes($0.kind) }
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || ($0.bundleID ?? "").localizedCaseInsensitiveContains(search) }
            .sorted(using: sortOrder) { $0.name != $1.name ? $0.name < $1.name : $0.key < $1.key }
    }

    var body: some View {
        @Bindable var model = model
        let rows = rows
        let selection = model.selectedAppKey
        Table(rows, selection: $model.selectedAppKey, sortOrder: $sortOrder) {
            TableColumn("Name", value: \.name) { app in
                HStack(spacing: PulseSpacing.small) {
                    AppIconView(bundlePath: app.bundlePath, kind: app.kind)
                    Text(app.name).lineLimit(1)
                    RestrictionBadge(restriction: app.restriction)
                    if model.settings.alertRules.mutedAppKeys.contains(app.key) {
                        Image(systemName: "bell.slash").font(PulseType.badge).foregroundStyle(.tertiary)
                            .help("Alerts muted")
                    }
                }
            }
            .width(min: 180, ideal: 260)
            TableColumn("CPU", value: \.cpuPercent) { app in
                HStack(spacing: PulseSpacing.small) {
                    UsageBar(fraction: app.cpuPercent / 100, color: MetricKind.cpu.color).frame(width: 36)
                    Text(PulseFormat.percent(app.cpuPercent)).monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .width(min: 90, ideal: 110)
            TableColumn("Memory", value: \.memoryBytes) { app in
                Text(app.isAccessible || app.memoryBytes > 0 ? PulseFormat.bytes(app.memoryBytes) : "—")
                    .monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 80, ideal: 96)
            TableColumn("Energy", value: \.energyRate) { app in
                Text(PulseFormat.power(app.energyRate)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 64, ideal: 76)
            TableColumn("Processes", value: \.processCount) { app in
                Text("\(app.processCount)").monospacedDigit().foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 64, ideal: 76)
            TableColumn("Threads", value: \.threadCount) { app in
                Text("\(app.threadCount)").monospacedDigit().foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 56, ideal: 64)
            TableColumn("Disk", value: \.diskTotalRate) { app in
                Text(PulseFormat.rate(app.diskTotalRate)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 72, ideal: 88)
            TableColumn("Type", value: \.kind.label) { app in
                Text(app.kind.label).foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 84)
        }
        .contextMenu(forSelectionType: String.self) { keys in
            if let key = keys.first, let app = model.app(forKey: key) { AppContextMenu(model: model, app: app) }
        } primaryAction: { keys in
            if keys.first != nil { showInspector = true }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Search apps")
        .navigationTitle("Apps")
        .navigationSubtitle("\(rows.count) running")
        .toolbar {
            ToolbarItem {
                Picker("Show", selection: $filter) {
                    ForEach(KindFilter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Filter by type")
            }
            ToolbarItem {
                Button("Quit", systemImage: "xmark.circle") {
                    if let key = selection, let app = model.app(forKey: key) { model.requestQuit(.app(app)) }
                }
                .disabled(selection.flatMap(model.app(forKey:))?.isControllable != true)
                .help("Quit the selected app")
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

extension AppSample {
    var diskTotalRate: Double { diskReadRate + diskWriteRate }
}

/// Detail for one app: live numbers, 24-hour history, its processes and actions.
struct AppDetailView: View {
    @Environment(PulseModel.self) private var model
    let appKey: String
    @State private var history: [AppPoint] = []
    @State private var showMemory = false
    @State private var chartSelection: Date?

    var body: some View {
        let app = model.app(forKey: appKey)
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.large) {
                if let app {
                    header(app)
                    Grid(horizontalSpacing: PulseSpacing.small, verticalSpacing: PulseSpacing.small) {
                        GridRow {
                            stat("CPU", PulseFormat.percent(app.cpuPercent), color: MetricKind.cpu.color)
                            stat("Memory", PulseFormat.bytes(app.memoryBytes), color: MetricKind.memory.color)
                        }
                        GridRow {
                            stat("CPU time", PulseFormat.cpuTime(app.cpuTime), color: .secondary)
                            stat("Energy", PulseFormat.power(app.energyRate), color: MetricKind.energy.color)
                        }
                    }
                    if let live = model.appLive[app.key], live.count > 2 {
                        VStack(alignment: .leading, spacing: PulseSpacing.xs) {
                            Text("CPU · last 15 minutes").font(PulseType.sectionLabel).foregroundStyle(.secondary)
                            Sparkline(values: live, color: MetricKind.cpu.color).frame(height: 40)
                        }
                    }
                    actions(app)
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
        .task(id: "\(appKey)-\(model.historyRevision)") { await loadHistory() }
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
            }
        }
    }

    private func stat(_ title: String, _ value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
            Text(title).font(PulseType.sectionLabel).foregroundStyle(.secondary)
            Text(value).font(PulseType.metricMedium).foregroundStyle(color == .secondary ? .primary : color)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(PulseSpacing.medium)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: PulseRadius.tile, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func actions(_ app: AppSample) -> some View {
        HStack {
            Button("Quit…", systemImage: "xmark.circle") { model.requestQuit(.app(app)) }
                .disabled(!app.isControllable)
            if let path = app.bundlePath {
                Button("Show in Finder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
            }
        }
        .controlSize(.regular)
        .help(app.restriction.explanation ?? "")
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: PulseSpacing.small) {
            HStack {
                Text("Last 24 hours").font(PulseType.headline)
                Spacer()
                Picker("Metric", selection: $showMemory) {
                    Text("CPU").tag(false)
                    Text("Memory").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if history.isEmpty {
                Text("History appears after Pulse has recorded this app for a minute.")
                    .font(PulseType.detail).foregroundStyle(.secondary)
            } else {
                let now = Date()
                TimelineChart(
                    points: history.map { TimelinePoint(date: $0.date,
                                                        value: showMemory ? $0.memoryAverage / PulseFormat.bytesPerGigabyte : $0.cpuAverage,
                                                        peak: showMemory ? $0.memoryMax / PulseFormat.bytesPerGigabyte : $0.cpuMax) },
                    kind: showMemory ? .memory : .cpu, domain: now.addingTimeInterval(-86_400)...now,
                    selection: $chartSelection,
                    format: showMemory ? { PulseFormat.gigabytes($0) } : { PulseFormat.percent($0) })
                    .frame(height: 140)
                let peak = history.max { $0.cpuMax < $1.cpuMax }
                if let peak {
                    Text("Peak CPU \(PulseFormat.percent(peak.cpuMax)) at \(peak.date.formatted(date: .omitted, time: .shortened)) · Peak memory \(PulseFormat.bytes(history.map(\.memoryMax).max() ?? 0))")
                        .font(PulseType.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func processList(_ app: AppSample) -> some View {
        VStack(alignment: .leading, spacing: PulseSpacing.small) {
            Text("Processes (\(app.processCount))").font(PulseType.headline)
            ForEach(model.processes(of: app).prefix(40)) { process in
                HStack(spacing: PulseSpacing.small) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(process.name).font(PulseType.detail).lineLimit(1).truncationMode(.middle)
                        Text("PID \(process.pid) · \(process.userName)").font(PulseType.caption).foregroundStyle(.secondary)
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

    private func loadHistory() async {
        guard let store = model.store else { return }
        let now = Date()
        history = (try? await store.appSeries(appKey: appKey, DateInterval(start: now.addingTimeInterval(-86_400), end: now))) ?? []
    }
}
