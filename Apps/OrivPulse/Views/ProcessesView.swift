import PulseCore
import PulseDesign
import SwiftUI

/// Activity ▸ Processes: every process on the Mac, with multi-select quit from a floating glass action bar.
struct ProcessesView: View {
    enum OwnerFilter: String, CaseIterable, Identifiable {
        case all, mine, system
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "All"
            case .mine: "My Processes"
            case .system: "System"
            }
        }
    }

    @Environment(PulseModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filter: OwnerFilter = .all
    @State private var selection = Set<ProcessKey>()
    @State private var sortOrder = [KeyPathComparator(\ProcessSample.cpuPercent, order: .reverse)]

    @State private var columns: TableColumnCustomization<ProcessSample> = StoredColumns.load("processesColumns")

    private var rows: [ProcessSample] {
        let currentUID = getuid()
        let search = model.processSearch
        return model.snapshot.processes
            .filter {
                switch filter {
                case .all: true
                case .mine: $0.uid == currentUID
                case .system: $0.kind == .system
                }
            }
            .filter {
                search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
                    || $0.appName.localizedCaseInsensitiveContains(search) || String($0.pid) == search
                    || $0.detail?.localizedCaseInsensitiveContains(search) == true
                    || $0.workingDirectory?.localizedCaseInsensitiveContains(search) == true
            }
            .sorted(using: sortOrder) { $0.name != $1.name ? $0.name < $1.name : $0.pid < $1.pid }
    }

    private var selectedProcesses: [ProcessSample] {
        model.snapshot.processes.filter { selection.contains($0.key) }
    }

    /// The app's icon for processes that live inside its bundle; tools it merely started keep a plain one.
    private func iconPath(_ process: ProcessSample) -> String? {
        guard let path = process.path, let end = path.range(of: ".app/") else { return nil }
        return String(path[..<path.index(before: end.upperBound)])
    }

    // MARK: Columns (in groups, because the compiler can't check one long table)

    @TableColumnBuilder<ProcessSample, KeyPathComparator<ProcessSample>>
    private var nameColumns: some TableColumnContent<ProcessSample, KeyPathComparator<ProcessSample>> {
        TableColumn("Name", value: \.name) { process in
            HStack(spacing: PulseSpacing.small) {
                AppIconView(bundlePath: iconPath(process), kind: process.kind, size: 18)
                Text(process.name).lineLimit(1).truncationMode(.middle)
                RestrictionBadge(restriction: process.restriction)
            }
            .help(process.path ?? process.name)
        }
        .width(min: 160, ideal: 200)
        .customizationID("name")
        .disabledCustomizationBehavior(.visibility)
        TableColumn("Details", value: \.activityDescription) { process in
            Text(process.activityDescription).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                .help(process.workingDirectory ?? process.activityDescription)
        }
        .width(min: 80, ideal: 150)
        .customizationID("details")
    }

    @TableColumnBuilder<ProcessSample, KeyPathComparator<ProcessSample>>
    private var usageColumns: some TableColumnContent<ProcessSample, KeyPathComparator<ProcessSample>> {
        TableColumn("CPU", value: \.cpuPercent) { process in
            // Idle processes stay quiet, so the busy ones stand out.
            QuietValue(process.isAccessible ? PulseFormat.percent(process.cpuPercent) : nil, secondary: process.cpuPercent < 0.1)
        }
        .width(min: 56, ideal: 68)
        .customizationID("cpu")
        TableColumn("Memory", value: \.memoryBytes) { process in
            QuietValue(process.isAccessible ? PulseFormat.bytes(process.memoryBytes) : nil)
        }
        .width(min: 76, ideal: 90)
        .customizationID("memory")
        TableColumn("Threads", value: \.threadCount) { process in
            QuietValue(process.isAccessible ? "\(process.threadCount)" : nil, secondary: true)
        }
        .width(min: 52, ideal: 60)
        .customizationID("threads")
        .defaultVisibility(.hidden)
    }

    @TableColumnBuilder<ProcessSample, KeyPathComparator<ProcessSample>>
    private var aboutColumns: some TableColumnContent<ProcessSample, KeyPathComparator<ProcessSample>> {
        TableColumn("PID", value: \.pid) { process in
            Text(String(process.pid)).monospacedDigit().foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .width(min: 52, ideal: 60)
        .customizationID("pid")
        .defaultVisibility(.hidden)
        TableColumn("User", value: \.userName) { process in
            Text(process.userName).foregroundStyle(.secondary).lineLimit(1)
        }
        .width(min: 60, ideal: 90)
        .customizationID("user")
        .defaultVisibility(.hidden)
        TableColumn("App", value: \.appName) { process in
            Text(process.appName).foregroundStyle(.secondary).lineLimit(1)
        }
        .width(min: 90, ideal: 130)
        .customizationID("app")
    }

    /// Off until chosen from the header's menu, so the usual columns have room.
    @TableColumnBuilder<ProcessSample, KeyPathComparator<ProcessSample>>
    private var extraColumns: some TableColumnContent<ProcessSample, KeyPathComparator<ProcessSample>> {
        TableColumn("Power", value: \.energyRate) { process in
            QuietValue(process.energyRate >= 0.001 ? PulseFormat.power(process.energyRate) : nil, secondary: true)
        }
        .width(min: 60, ideal: 72)
        .customizationID("energy")
        .defaultVisibility(.hidden)
        TableColumn("Disk", value: \.diskTotalRate) { process in
            QuietValue(process.diskTotalRate >= 1 ? PulseFormat.rate(process.diskTotalRate) : nil, secondary: true)
        }
        .width(min: 72, ideal: 88)
        .customizationID("disk")
        .defaultVisibility(.hidden)
    }

    var body: some View {
        @Bindable var model = model
        let rows = rows
        let hidden = model.snapshot.processes.reduce(0) { $0 + ($1.isAccessible ? 0 : 1) }
        Table(rows, selection: $selection, sortOrder: $sortOrder, columnCustomization: $columns) {
            nameColumns
            usageColumns
            aboutColumns
            extraColumns
        }
        .contextMenu(forSelectionType: ProcessKey.self) { keys in
            let chosen = model.snapshot.processes.filter { keys.contains($0.key) }
            Button(chosen.count > 1 ? "Quit \(chosen.count) Processes…" : "Quit Process…") {
                model.requestQuit(.processes(chosen))
            }
            .disabled(!chosen.contains { $0.restriction == .none })
            if let path = chosen.first?.path, chosen.count == 1 {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
            }
        }
        .onDeleteCommand {
            let chosen = selectedProcesses.filter { $0.restriction == .none }
            if !chosen.isEmpty { model.requestQuit(.processes(chosen)) }
        }
        .onChange(of: columns) { StoredColumns.save(columns, "processesColumns") }
        .searchable(text: $model.processSearch, placement: .toolbar, prompt: "Search name, app, folder or PID")
        .navigationTitle("Activity")
        #if DEBUG
        .onChange(of: model.selectsForCapture) { _, isOn in
            selection = isOn ? Set(model.snapshot.processes.filter { $0.restriction == .none }.max { $0.cpuPercent < $1.cpuPercent }.map { [$0.key] } ?? []) : []
        }
        #endif
        // macOS hides other users' usage without an admin helper; say so quietly, with the lock icons as detail.
        .navigationSubtitle(hidden > 0 ? "\(rows.count) processes · \(hidden) hidden by macOS" : "\(rows.count) processes")
        .toolbar {
            ToolbarItem { ActivityModePicker() }
            ToolbarSpacer(.fixed)
            ToolbarItem {
                Picker("Show", selection: $filter) {
                    ForEach(OwnerFilter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .help("Choose whose processes to show")
            }
            ToolbarItem { InspectorButton(hasSelection: !selection.isEmpty) }
        }
        .overlay {
            if rows.isEmpty {
                if !model.processSearch.isEmpty {
                    PulseEmptyState("No Matching Processes", symbol: "magnifyingglass",
                                    message: "No process here matches “\(model.processSearch)”.") {
                        Button("Clear Search") { model.processSearch = "" }
                    }
                } else if model.snapshot.date == .distantPast {
                    PulseEmptyState("Measuring…", symbol: "terminal", message: "The first reading takes a few seconds.")
                }
            }
        }
        .onChange(of: selection.isEmpty, initial: true) { _, isEmpty in model.hasFloatingBar = !isEmpty }
        .onDisappear { model.hasFloatingBar = false }
        .overlay(alignment: .bottom) {
            let chosen = selectedProcesses
            ZStack {
                if !chosen.isEmpty {
                    SelectionActionBar(processes: chosen) { selection = [] }
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(PulseMotion.navigation(reduceMotion: reduceMotion), value: chosen.isEmpty)
        }
        .inspector(isPresented: model.inspectorPresented(hasSelection: !selection.isEmpty)) {
            Group {
                if selection.count == 1, let process = selectedProcesses.first {
                    ProcessDetailView(process: process)
                } else {
                    PulseEmptyState(selectedProcesses.isEmpty ? "Not Running" : "\(selection.count) Processes Selected",
                                    symbol: "terminal", message: selectedProcesses.isEmpty ? "This process has quit." : "Select one process to see its details.")
                }
            }
            .inspectorColumnWidth(min: 280, ideal: PulseLayout.inspectorWidth, max: 460)
            .environment(model)
        }
    }
}

/// Floating Liquid Glass control group: appears only while processes are selected.
private struct SelectionActionBar: View {
    @Environment(PulseModel.self) private var model
    let processes: [ProcessSample]
    let clear: () -> Void

    var body: some View {
        let controllable = processes.filter { $0.restriction == .none }
        HStack(spacing: PulseSpacing.medium) {
            Text("\(processes.count) selected")
                .font(PulseType.bodyEmphasized)
                .monospacedDigit()
            if controllable.count < processes.count {
                Text("\(processes.count - controllable.count) protected")
                    .font(PulseType.detail)
                    .foregroundStyle(.secondary)
            }
            Divider().frame(height: 16)
            Button("Quit…", systemImage: "xmark.circle") { model.requestQuit(.processes(processes)) }
                .disabled(controllable.isEmpty)
            Button("Clear Selection", systemImage: "xmark", action: clear)
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .help("Clear the selection")
        }
        .padding(.horizontal, PulseSpacing.large)
        .padding(.vertical, PulseSpacing.small)
        .pulseGlass(in: Capsule())
        .padding(.bottom, PulseSpacing.xl)
    }
}

/// Inspector for one process: what it is, what it uses and what started it. Laid out like an app's.
private struct ProcessDetailView: View {
    @Environment(PulseModel.self) private var model
    let process: ProcessSample

    var body: some View {
        let parent = model.snapshot.processes.first { $0.pid == process.parentPID }
        let app = model.app(forKey: process.appKey)
        let isKnown = process.isAccessible
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.large) {
                HStack(spacing: PulseSpacing.medium) {
                    AppIconView(bundlePath: app?.bundlePath, kind: process.kind, size: 44)
                    VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                        Text(process.name).font(PulseType.title).lineLimit(2).textSelection(.enabled)
                        if !process.activityDescription.isEmpty {
                            Text(process.activityDescription).font(PulseType.caption).foregroundStyle(.secondary).lineLimit(3)
                        }
                        Text("Part of \(process.appName) · PID \(String(process.pid))").font(PulseType.caption).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: PulseSpacing.small) {
                    Button("Quit…") { model.requestQuit(.processes([process])) }.disabled(process.restriction != .none)
                    if let app { Button("Show App") { model.showApp(app.key) } }
                    if let path = process.path {
                        Button("Show in Finder", systemImage: "folder") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                        }
                        .labelStyle(.iconOnly).help("Show in Finder")
                    }
                }
                if let explanation = process.restriction.explanation {
                    Label(explanation, systemImage: "lock.fill").font(PulseType.caption).foregroundStyle(.secondary)
                }
                Grid(horizontalSpacing: PulseSpacing.small, verticalSpacing: PulseSpacing.small) {
                    GridRow {
                        InspectorStat(.cpu, "CPU", isKnown ? PulseFormat.percent(process.cpuPercent) : "—")
                        InspectorStat(.memory, "Memory", isKnown ? PulseFormat.bytes(process.memoryBytes) : "—")
                    }
                    GridRow {
                        InspectorStat(.energy, "Power", process.energyRate >= 0.001 ? PulseFormat.power(process.energyRate) : "—")
                        InspectorStat(nil, "Threads", isKnown ? "\(process.threadCount)" : "—")
                    }
                }
                section("Now") {
                    fact("CPU time", isKnown ? PulseFormat.cpuTime(process.cpuTime) : nil)
                    fact("Disk read", isKnown ? PulseFormat.rate(process.diskReadRate) : nil)
                    fact("Disk written", isKnown ? PulseFormat.rate(process.diskWriteRate) : nil)
                }
                section("About") {
                    fact("Started by", parent.map { "\($0.name) (\($0.pid))" } ?? String(process.parentPID))
                    fact("User", process.userName)
                    fact("Running for", PulseFormat.duration(Date().timeIntervalSince(process.startDate)))
                    if let folder = process.workingDirectory { fact("Folder", ProcessDetails.abbreviatingHome(folder)) }
                    if let path = process.path {
                        VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                            Text("Path").foregroundStyle(.secondary)
                            Text(path).font(PulseType.caption).textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(PulseSpacing.large)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: PulseSpacing.small) {
            Text(title).font(PulseType.headline)
            VStack(spacing: PulseSpacing.small, content: content)
                .font(PulseType.detail)
                .padding(PulseSpacing.medium)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: PulseRadius.tile, style: .continuous))
        }
    }

    private func fact(_ title: String, _ value: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: PulseSpacing.small) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: PulseSpacing.small)
            Text(value ?? "—").monospacedDigit().multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }
}

extension ProcessSample {
    var diskTotalRate: Double { diskReadRate + diskWriteRate }

    /// What the process is doing and where, e.g. "node vite dev · ~/Projects/site" or "Renderer".
    var activityDescription: String {
        [detail, workingDirectory.map(ProcessDetails.abbreviatingHome)].compactMap { $0 }.joined(separator: " · ")
    }
}
