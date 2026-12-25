import AppKit
import Observation
import PulseCore

/// Settings-free state for the Storage section, kept while Pulse runs so results survive switching sections.
/// Nothing is scanned until the person asks.
@MainActor
@Observable
final class StorageModel {
    private(set) var items: [StorageItem] = []
    private(set) var isScanning = false
    private(set) var lastScan: Date?
    private(set) var folder: URL?
    var selection = Set<StorageItem.ID>()
    @ObservationIgnored private var task: Task<Void, Never>?

    var selectedItems: [StorageItem] { items.filter { selection.contains($0.id) } }

    func items(in category: StorageItem.Category) -> [StorageItem] { items.filter { $0.category == category } }

    func scan() {
        run { StorageScanner.scan() } merge: { found, model in
            model.items = found + model.items(in: .largeFiles)
            model.lastScan = Date()
        }
    }

    func findLargeFiles(in folder: URL) {
        self.folder = folder
        run { StorageScanner.largeFiles(in: folder) } merge: { found, model in
            model.items = model.items.filter { $0.category != .largeFiles } + found
        }
    }

    func cancel() {
        task?.cancel()
        isScanning = false
    }

    private func run(_ work: @escaping @Sendable () -> [StorageItem], merge: @escaping (([StorageItem]), StorageModel) -> Void) {
        task?.cancel()
        isScanning = true
        let scan = Task.detached(priority: .utility) { work() }
        task = Task {
            let found = await withTaskCancellationHandler { await scan.value } onCancel: { scan.cancel() }
            guard !Task.isCancelled else { return }
            merge(found, self)
            selection.formIntersection(items.map(\.id))
            isScanning = false
        }
    }

    /// An app's cache is named after its bundle ID; while that app is open its cache is in use.
    func isInUse(_ item: StorageItem) -> Bool {
        item.category == .caches && !NSRunningApplication.runningApplications(withBundleIdentifier: item.name).isEmpty
    }

    /// Moves the selected items to the Trash and reports what happened.
    func trashSelected() async -> Toast {
        let chosen = selectedItems.filter { !isInUse($0) }
        let results = await Task.detached(priority: .userInitiated) {
            chosen.map { item -> (StorageItem, String?) in
                do { try StorageScanner.moveToTrash(item); return (item, nil) } catch { return (item, error.localizedDescription) }
            }
        }.value
        let moved = results.filter { $0.1 == nil }.map(\.0)
        let movedIDs = Set(moved.map(\.id))
        items.removeAll { movedIDs.contains($0.id) }
        selection.subtract(movedIDs)
        let size = PulseFormat.bytes(moved.reduce(0) { $0 + $1.bytes })
        if let failure = results.first(where: { $0.1 != nil }) {
            return Toast(message: "Moved \(moved.count) of \(results.count). \(failure.0.name): \(failure.1 ?? "")", isError: true)
        }
        return Toast(message: "Moved \(size) to the Trash. Empty the Trash to free the space.", isError: false)
    }
}
