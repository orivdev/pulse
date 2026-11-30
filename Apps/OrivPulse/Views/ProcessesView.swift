import PulseCore
import PulseDesign
import SwiftUI

/// Every process on the Mac, with multi-select quit from a floating glass action bar.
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
    @State private var search = ""
    @State private var filter: OwnerFilter = .all
    @State private var selection = Set<ProcessKey>()
    @State private var sortOrder = [KeyPathComparator(\ProcessSample.cpuPercent, order: .reverse)]

    private var rows: [ProcessSample] {
        let currentUID = getuid()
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
            }
            .sorted(using: sortOrder) { $0.name != $1.name ? $0.name < $1.name : $0.pid < $1.pid }
    }

    private var selectedProcesses: [ProcessSample] {
        model.snapshot.processes.filter { selection.contains($0.key) }
    }

    var body: some View {
        let rows = rows
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Name", value: \.name) { process in
                HStack(spacing: PulseSpacing.small) {
                    Text(process.name).lineLimit(1).truncationMode(.middle)
                    RestrictionBadge(restriction: process.restriction)
                }
                .help(process.path ?? process.name)
            }
            .width(min: 160, ideal: 240)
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
        .searchable(text: $search, placement: .toolbar, prompt: "Search name, app or PID")
        .navigationTitle("Processes")
        .navigationSubtitle("\(rows.count) of \(model.snapshot.processes.count)")
        .toolbar {
            ToolbarItem {
                Picker("Show", selection: $filter) {
                    ForEach(OwnerFilter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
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
        .safeAreaInset(edge: .top, spacing: 0) {
            if model.snapshot.processes.contains(where: { !$0.isAccessible }) {
                Label("Usage for some system processes is hidden by macOS. Reading them needs an admin helper, planned for a later version.",
                      systemImage: "info.circle")
                    .font(PulseType.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, PulseSpacing.large)
                    .padding(.vertical, PulseSpacing.small)
                    .background(.bar)
            }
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
