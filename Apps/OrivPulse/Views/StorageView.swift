import PulseCore
import PulseDesign
import SwiftUI

/// Storage: what takes up space and is usually safe to remove. The person reviews and chooses; Pulse only
/// moves things to the Trash.
struct StorageView: View {
    @Environment(PulseModel.self) private var model
    @State private var choosingFolder = false
    @State private var confirming = false

    var body: some View {
        let storage = model.storage
        let selected = storage.selectedItems
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.xl) {
                if let disk = model.snapshot.system.disk { DiskCard(disk: disk) }
                if storage.lastScan == nil, !storage.isScanning, storage.items.isEmpty {
                    PulseEmptyState("See What's Using Space", symbol: "internaldrive",
                                    message: "Pulse measures caches, developer files and logs in your home folder. It reads sizes only, and removes nothing until you choose.") {
                        Button("Scan Caches and Developer Files") { storage.scan() }
                            .buttonStyle(.borderedProminent)
                        Button("Find Large Files…") { choosingFolder = true }
                    }
                        .frame(height: 260)
                }
                ForEach(StorageItem.Category.allCases, id: \.self) { category in
                    let items = storage.items(in: category)
                    if !items.isEmpty { CategoryCard(category: category, items: items, storage: storage) }
                }
                if storage.lastScan != nil, storage.items.isEmpty, !storage.isScanning {
                    PulseEmptyState("Nothing Worth Removing", symbol: "checkmark.circle",
                                    message: "No cache, developer file or log is larger than \(PulseFormat.bytes(StorageScanner.minimumItemBytes)).")
                        .frame(height: 220)
                }
            }
            .padding(PulseSpacing.xl)
            .padding(.bottom, selected.isEmpty ? 0 : 60)
            .frame(maxWidth: PulseLayout.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Storage")
        .navigationSubtitle(subtitle(storage))
        .toolbar {
            ToolbarItem {
                Button("Find Large Files…", systemImage: "doc.badge.ellipsis") { choosingFolder = true }
                    .labelStyle(.titleAndIcon)
                    .help("Choose a folder and list its files over 100 MB")
                    .disabled(storage.isScanning)
            }
            ToolbarItem {
                if storage.isScanning {
                    Button("Stop", systemImage: "stop.fill") { storage.cancel() }
                        .labelStyle(.titleAndIcon)
                        .help("Stop scanning")
                } else {
                    Button("Scan", systemImage: "arrow.clockwise") { storage.scan() }
                        .labelStyle(.titleAndIcon)
                        .help("Measure caches, developer files and logs")
                }
            }
        }
        .overlay(alignment: .bottom) {
            if !selected.isEmpty {
                HStack(spacing: PulseSpacing.medium) {
                    Text("\(selected.count) selected · \(PulseFormat.bytes(selected.reduce(0) { $0 + $1.bytes }))")
                        .font(PulseType.bodyEmphasized).monospacedDigit()
                    Divider().frame(height: 16)
                    Button("Move to Trash…", systemImage: "trash") { confirming = true }
                        .keyboardShortcut(.delete, modifiers: .command)
                }
                .padding(.horizontal, PulseSpacing.large)
                .padding(.vertical, PulseSpacing.small)
                .pulseGlass(in: Capsule())
                .padding(.bottom, PulseSpacing.xl)
            }
        }
        .onChange(of: selected.isEmpty, initial: true) { _, isEmpty in model.hasFloatingBar = !isEmpty }
        .onDisappear { model.hasFloatingBar = false }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case let .success(url) = result { storage.findLargeFiles(in: url) }
        }
        .confirmationDialog(confirmTitle(selected), isPresented: $confirming) {
            Button("Move to Trash", role: .destructive) {
                Task { model.show(await storage.trashSelected()) }
            }
        } message: {
            Text(confirmMessage(selected))
        }
    }

    private func subtitle(_ storage: StorageModel) -> String {
        if storage.isScanning { return "Scanning…" }
        guard let date = storage.lastScan else { return "Not scanned yet" }
        return "Scanned \(date.formatted(.relative(presentation: .named)))"
    }

    private func confirmTitle(_ items: [StorageItem]) -> String {
        items.count == 1 ? "Move “\(items[0].name)” to the Trash?" : "Move \(items.count) items to the Trash?"
    }

    private func confirmMessage(_ items: [StorageItem]) -> String {
        let personal = items.contains { $0.category == .largeFiles }
            ? "This includes your own files. " : ""
        return personal + "You can put them back from the Trash until you empty it. The space is freed when you do."
    }
}

private struct DiskCard: View {
    let disk: DiskStats

    var body: some View {
        let used = disk.total > disk.free ? disk.total - disk.free : 0
        let fraction = disk.total == 0 ? 0 : Double(used) / Double(disk.total)
        PulseCard {
            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                SectionHeader("\(PulseFormat.bytes(disk.free)) free",
                              subtitle: "of \(PulseFormat.bytes(disk.total)) on your startup disk, counting space macOS can clear itself") {
                    let level = StatusLevel(diskFreeFraction: 1 - fraction)
                    if level != .normal { StatusBadge(level, text: "Low space") }
                }
                UsageBar(fraction: fraction, color: MetricKind.disk.color, height: 8)
            }
        }
    }
}

private struct CategoryCard: View {
    let category: StorageItem.Category
    let items: [StorageItem]
    let storage: StorageModel
    @State private var showsAll = false
    private static let limit = 12

    var body: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                SectionHeader(category.title, subtitle: category.explanation) {
                    Text(PulseFormat.bytes(items.reduce(0) { $0 + $1.bytes })).font(PulseType.headline).monospacedDigit()
                }
                ForEach(showsAll ? items[...] : items.prefix(Self.limit)) { StorageRow(item: $0, storage: storage) }
                if items.count > Self.limit {
                    Button(showsAll ? "Show Fewer" : "Show All \(items.count)") { showsAll.toggle() }.buttonStyle(.link)
                }
            }
        }
    }
}

private struct StorageRow: View {
    let item: StorageItem
    let storage: StorageModel

    var body: some View {
        let inUse = storage.isInUse(item)
        HStack(spacing: PulseSpacing.small) {
            Toggle(item.name, isOn: Binding {
                storage.selection.contains(item.id)
            } set: { isOn in
                if isOn { storage.selection.insert(item.id) } else { storage.selection.remove(item.id) }
            })
            .toggleStyle(.checkbox).labelsHidden()
            .disabled(inUse)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.name).lineLimit(1).truncationMode(.middle)
                Text(inUse ? "In use. Quit its app first." : detail).font(PulseType.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: PulseSpacing.small)
            Text(PulseFormat.bytes(item.bytes)).font(PulseType.metricInline)
            Button("Show in Finder", systemImage: "folder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .help("Show in Finder")
        }
        .accessibilityElement(children: .contain)
    }

    private var detail: String {
        let folder = ProcessDetails.abbreviatingHome(item.url.deletingLastPathComponent().path)
        return "\(folder) · Changed \(item.modified.formatted(.relative(presentation: .named)))"
    }
}
