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
                DiskCard()
                if storage.isScanning {
                    ScanningCard(title: storage.scanTitle) { storage.cancel() }
                } else if storage.lastScan == nil, storage.items.isEmpty {
                    PulseCard { PulseEmptyState("See What's Using Space", symbol: "internaldrive",
                                    message: "Pulse measures caches, developer files and logs in your home folder. It reads sizes only, and removes nothing until you choose.") {
                        Button("Scan Caches and Developer Files") { storage.scan() }
                            .buttonStyle(.borderedProminent)
                        Button("Find Large Files…") { choosingFolder = true }
                    }
                    .frame(maxWidth: .infinity).frame(height: 300)
                    }
                }
                if let folder = storage.folder, !storage.isScanning, storage.items(in: .largeFiles).isEmpty {
                    PulseCard {
                        Label("No files over 100 MB in “\(folder.lastPathComponent)”.", systemImage: "checkmark.circle")
                            .font(PulseType.detail).foregroundStyle(.secondary)
                    }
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
        #if DEBUG
        .onChange(of: model.selectsForCapture) { _, isOn in
            storage.selection = isOn ? Set(storage.selectable(in: .developer).prefix(3).map(\.id)) : []
        }
        #endif
        .navigationSubtitle(subtitle(storage))
        .toolbar {
            ToolbarItem {
                Button("Large Files…", systemImage: "doc.badge.ellipsis") { choosingFolder = true }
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
                    Text("\(selected.count) selected · \(PulseFormat.space(selected.reduce(0) { $0 + $1.bytes }))")
                        .font(PulseType.bodyEmphasized).monospacedDigit()
                    Divider().frame(height: 16)
                    Button("Clear") { storage.selection = [] }
                        .buttonStyle(.borderless)
                        .help("Clear the selection")
                    Button("Move to Trash…", systemImage: "trash") { confirming = true }
                        .buttonStyle(.borderedProminent)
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
        items.count == 1 ? "Move “\(model.storage.name(of: items[0]))” to the Trash?" : "Move \(items.count) items to the Trash?"
    }

    private func confirmMessage(_ items: [StorageItem]) -> String {
        let personal = items.contains { $0.category == .largeFiles }
            ? "This includes your own files. " : ""
        return personal + "You can put them back from the Trash until you empty it. The space is freed when you do."
    }
}

/// Reads the disk itself, so a new reading redraws this card and not the lists below it.
private struct DiskCard: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        if let disk = model.snapshot.system.disk {
            let level = StatusLevel(diskFreeFraction: disk.freeFraction)
            PulseCard {
                VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                    SectionHeader("\(PulseFormat.space(disk.free)) free",
                                  subtitle: "of \(PulseFormat.space(disk.total)) on your startup disk, counting space macOS can clear itself") {
                        if level != .normal { StatusBadge(level, text: level == .critical ? "Almost full" : "Low space") }
                    }
                    UsageBar(fraction: 1 - disk.freeFraction, color: MetricKind.disk.color, height: 8)
                }
            }
        }
    }
}

private struct ScanningCard: View {
    let title: String
    let stop: () -> Void

    var body: some View {
        PulseCard {
            HStack(spacing: PulseSpacing.medium) {
                ProgressView().controlSize(.small)
                VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                    Text(title).font(PulseType.bodyEmphasized)
                    Text("Reading sizes only. This can take a minute.").font(PulseType.detail).foregroundStyle(.secondary)
                }
                Spacer(minLength: PulseSpacing.small)
                Button("Stop", action: stop)
            }
        }
        .accessibilityElement(children: .contain)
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
                HStack(alignment: .firstTextBaseline, spacing: PulseSpacing.small) {
                    SectionHeader(category.title, subtitle: category.explanation)
                    selectButton
                    Text("\(items.count) \(items.count == 1 ? "item" : "items")").font(PulseType.caption).foregroundStyle(.secondary)
                    Text(PulseFormat.space(items.reduce(0) { $0 + $1.bytes })).font(PulseType.headline).monospacedDigit()
                }
                let largest = Double(max(items.first?.bytes ?? 1, 1))
                ForEach(showsAll ? items[...] : items.prefix(Self.limit)) {
                    StorageRow(item: $0, storage: storage, fraction: Double($0.bytes) / largest)
                }
                if items.count > Self.limit {
                    Button(showsAll ? "Show Fewer" : "Show All \(items.count)") { showsAll.toggle() }.buttonStyle(.link)
                }
            }
        }
    }

    @ViewBuilder private var selectButton: some View {
        let selectable = storage.selectable(in: category).map(\.id)
        if !selectable.isEmpty {
            let isAllSelected = storage.selection.isSuperset(of: selectable)
            Button(isAllSelected ? "Deselect All" : selectable.count == items.count ? "Select All" : "Select Available (\(selectable.count))") {
                if isAllSelected { storage.selection.subtract(selectable) } else { storage.selection.formUnion(selectable) }
            }
            .buttonStyle(.link)
            .help(selectable.count == items.count ? "" : "Caches of open apps are left out")
        }
    }
}

private struct StorageRow: View {
    let item: StorageItem
    let storage: StorageModel
    let fraction: Double

    var body: some View {
        let inUse = storage.isInUse(item)
        HStack(spacing: PulseSpacing.small) {
            Toggle(storage.name(of: item), isOn: Binding {
                storage.selection.contains(item.id)
            } set: { isOn in
                if isOn { storage.selection.insert(item.id) } else { storage.selection.remove(item.id) }
            })
            .toggleStyle(.checkbox).labelsHidden()
            .disabled(inUse)
            VStack(alignment: .leading, spacing: 0) {
                Text(storage.name(of: item)).lineLimit(1).truncationMode(.middle)
                Text(inUse ? "In use. Quit its app first." : detail).font(PulseType.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: PulseSpacing.small)
            UsageBar(fraction: fraction, color: MetricKind.disk.color).frame(width: PulseLayout.inlineBarWidth)
            Text(PulseFormat.bytes(item.bytes)).font(PulseType.metricInline).frame(width: 72, alignment: .trailing)
            Button("Show in Finder", systemImage: "folder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .help("Show in Finder")
        }
        .help(ProcessDetails.abbreviatingHome(item.url.path))
        .accessibilityElement(children: .contain)
    }

    private var detail: String {
        // Once an app's name is shown, the folder's own name says which cache this is.
        let shown = storage.name(of: item) == item.name ? item.url.deletingLastPathComponent() : item.url
        let folder = ProcessDetails.abbreviatingHome(shown.path)
        return "\(folder) · Changed \(item.modified.formatted(.relative(presentation: .named)))"
    }
}
