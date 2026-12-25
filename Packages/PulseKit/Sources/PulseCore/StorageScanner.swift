import Darwin
import Foundation

/// Something on disk that can be reviewed and moved to the Trash.
public struct StorageItem: Identifiable, Hashable, Sendable {
    public enum Category: String, CaseIterable, Sendable {
        case caches, developer, logs, largeFiles

        public var title: String {
            switch self {
            case .caches: "App caches"
            case .developer: "Developer files"
            case .logs: "Logs"
            case .largeFiles: "Large files"
            }
        }

        public var explanation: String {
            switch self {
            case .caches: "Copies apps keep to work faster. Apps make them again when needed, so the next launch can be slower."
            case .developer: "Build output, device support and package downloads. Tools rebuild or download them again."
            case .logs: "Records apps keep for finding problems."
            case .largeFiles: "Your own files over 100 MB in the folder you chose. Pulse can't tell whether you need them."
            }
        }
    }

    public var id: String { url.path }
    public let url: URL
    public let category: Category
    /// Space used on disk, in bytes.
    public let bytes: UInt64
    public let modified: Date
    /// The folder that was scanned. An item is only ever moved while it is still inside it.
    public let root: URL
    let device: Int32
    let inode: UInt64

    public var name: String { url.lastPathComponent }
}

/// Measures caches, developer files, logs and large files. It only reads sizes and dates, never contents.
///
/// Nothing is removed here, and nothing is ever deleted: `moveToTrash` puts one reviewed item in the Trash,
/// where the person can still get it back.
public enum StorageScanner {
    public static let minimumItemBytes: UInt64 = 10_000_000
    public static let largeFileBytes: UInt64 = 100_000_000

    /// The folders whose direct children are listed, relative to the home folder. macOS's own caches are left alone.
    static let folders: [(path: String, category: StorageItem.Category)] = [
        ("Library/Caches", .caches),
        ("Library/Developer/Xcode/DerivedData", .developer),
        ("Library/Developer/Xcode/iOS DeviceSupport", .developer),
        ("Library/Developer/Xcode/watchOS DeviceSupport", .developer),
        ("Library/Developer/CoreSimulator/Caches", .developer),
        (".cache", .developer),
        (".npm/_cacache", .developer),
        (".gradle/caches", .developer),
        (".cargo/registry", .developer),
        ("Library/Logs", .logs),
    ]

    /// Every known item of at least `minimumItemBytes`, largest first. Stops early when the task is cancelled.
    public static func scan(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                            minimumBytes: UInt64 = minimumItemBytes) -> [StorageItem] {
        var items: [StorageItem] = []
        for folder in folders {
            let root = home.appending(path: folder.path, directoryHint: .isDirectory)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
            for name in names where !isExcluded(name) {
                if Task.isCancelled { return [] }
                if let item = item(at: root.appending(path: name), root: root, category: folder.category),
                   item.bytes >= minimumBytes { items.append(item) }
            }
        }
        return items.sorted { $0.bytes > $1.bytes }
    }

    /// Files of at least `minimumBytes` in a folder the person chose. Skips hidden files and the insides of
    /// packages (such as a photo library), which must not be taken apart.
    public static func largeFiles(in folder: URL, minimumBytes: UInt64 = largeFileBytes) -> [StorageItem] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys,
                                                         options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var items: [StorageItem] = []
        while let url = files.nextObject() as? URL {
            if Task.isCancelled { return [] }
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                  UInt64(values.totalFileAllocatedSize ?? 0) >= minimumBytes,
                  let item = item(at: url, root: folder, category: .largeFiles) else { continue }
            items.append(item)
        }
        return items.sorted { $0.bytes > $1.bytes }
    }

    /// macOS caches whose folders don't start with com.apple.
    private static let systemCaches: Set<String> = ["CloudKit", "GeoServices", "FamilyCircle", "PassKit", "SiriTTS", "GameKit"]

    static func isExcluded(_ name: String) -> Bool {
        systemCaches.contains(name) ||
                name.hasPrefix("com.apple.") || name == ".DS_Store" || name == ".localized" || name.hasPrefix("dev.oriv.pulse")
    }

    static func item(at url: URL, root: URL, category: StorageItem.Category) -> StorageItem? {
        var info = stat()
        guard lstat(url.path, &info) == 0, isFileOrFolder(info) else { return nil }
        return StorageItem(url: url, category: category, bytes: size(of: url),
                           modified: Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)),
                           root: root, device: info.st_dev, inode: info.st_ino)
    }

    private static func isFileOrFolder(_ info: stat) -> Bool {
        let type = info.st_mode & S_IFMT
        return type == S_IFREG || type == S_IFDIR
    }

    /// Disk space used by a file or everything in a folder. Doesn't follow links or cross volumes, and counts
    /// a file with several hard links once.
    static func size(of url: URL) -> UInt64 {
        guard let path = strdup(url.path) else { return 0 }
        defer { free(path) }
        var paths: [UnsafeMutablePointer<CChar>?] = [path, nil]
        guard let stream = fts_open(&paths, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else { return 0 }
        defer { fts_close(stream) }
        var total: UInt64 = 0
        var linked = Set<UInt64>()
        var visited = 0
        while let entry = fts_read(stream) {
            visited += 1
            if visited % 512 == 0, Task.isCancelled { return 0 }
            let kind = Int32(entry.pointee.fts_info)
            guard kind == FTS_F || kind == FTS_D, let info = entry.pointee.fts_statp?.pointee else { continue }
            if kind == FTS_F, info.st_nlink > 1, !linked.insert(info.st_ino).inserted { continue }
            total += UInt64(max(info.st_blocks, 0)) * 512
        }
        return total
    }

    public enum TrashError: LocalizedError, Equatable {
        case changed, outsideFolder

        public var errorDescription: String? {
            switch self {
            case .changed: "It changed since the scan. Scan again to review it."
            case .outsideFolder: "It's no longer in the folder that was scanned."
            }
        }
    }

    /// Moves one item to the Trash, after checking it's still the same item in the same place. Returns where it went.
    @discardableResult
    public static func moveToTrash(_ item: StorageItem) throws -> URL? {
        let root = item.root.resolvingSymlinksInPath().path
        let parent = item.url.deletingLastPathComponent().resolvingSymlinksInPath().path
        guard !item.name.isEmpty, item.name != "..", parent == root || (item.category == .largeFiles && parent.hasPrefix(root + "/"))
        else { throw TrashError.outsideFolder }
        var info = stat()
        guard lstat(item.url.path, &info) == 0, isFileOrFolder(info), info.st_dev == item.device, info.st_ino == item.inode
        else { throw TrashError.changed }
        var trashed: NSURL?
        try FileManager.default.trashItem(at: item.url, resultingItemURL: &trashed)
        return trashed as URL?
    }
}
