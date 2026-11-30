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

    var body: some View {
        @Bindable var model = model
        let rows = rows
        let hidden = model.snapshot.processes.reduce(0) { $0 + ($1.isAccessible ? 0 : 1) }
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Name", value: \.name) { process in
                HStack(spacing: PulseSpacing.small) {
                    Text(process.name).lineLimit(1).truncationMode(.middle)
                    RestrictionBadge(restriction: process.restriction)
                }
                .help(process.path ?? process.name)
            }
            .width(min: 160, ideal: 220)
            TableColumn("Details", value: \.activityDescription) { process in
                Text(process.activityDescription).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .help(process.workingDirectory ?? process.activityDescription)
            }
            .width(min: 80, ideal: 200)
            TableColumn("CPU", value: \.cpuPercent) { process in
                Text(process.isAccessible ? PulseFormat.percent(process.cpuPercent) : "—").monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 56, ideal: 68)
            TableColumn("Memory", value: \.memoryBytes) { process in
                Text(process.isAccessible ? PulseFormat.bytes(process.memoryBytes) : "—").monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 76, ideal: 90)
            TableColumn("Threads", value: \.threadCount) { process in
                Text(process.isAccessible ? "\(process.threadCount)" : "—").monospacedDigit().foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 52, ideal: 60)
            TableColumn("PID", value: \.pid) { process in
                Text(String(process.pid)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 52, ideal: 60)
            TableColumn("User", value: \.userName) { process in
                Text(process.userName).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 60, ideal: 90)
            TableColumn("App", value: \.appName) { process in
                Text(process.appName).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 100, ideal: 150)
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
        .searchable(text: $model.processSearch, placement: .toolbar, prompt: "Search name, app, folder or PID")
        .navigationTitle("Activity")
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
        }
        .onChange(of: selection.isEmpty, initial: true) { _, isEmpty in model.hasFloatingBar = !isEmpty }
        .onDisappear { model.hasFloatingBar = false }
        .overlay(alignment: .bottom) {
            let chosen = selectedProcesses
            ZStack {
                if !chosen.isEmpty {
                    SelectionActionBar(processes: chosen)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(PulseMotion.adaptive(reduceMotion, PulseMotion.spring), value: chosen.isEmpty)
        }
    }
}

/// Floating Liquid Glass control group: appears only while processes are selected.
private struct SelectionActionBar: View {
    @Environment(PulseModel.self) private var model
    let processes: [ProcessSample]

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
        }
        .padding(.horizontal, PulseSpacing.large)
        .padding(.vertical, PulseSpacing.small)
        .pulseGlass(in: Capsule())
        .padding(.bottom, PulseSpacing.xl)
    }
}

extension ProcessSample {
    /// What the process is doing and where, e.g. "node vite dev · ~/Projects/site" or "Renderer".
    var activityDescription: String {
        [detail, workingDirectory.map(ProcessDetails.abbreviatingHome)].compactMap { $0 }.joined(separator: " · ")
    }
}
