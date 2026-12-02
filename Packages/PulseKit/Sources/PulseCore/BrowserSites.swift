import Foundation

/// Which sites a browser's web content processes are showing, for browsers that share it.
///
/// macOS names every WebKit content process "<App> Web Content", and other apps can't see which
/// tab a process belongs to. Oriv Browser, which shares a developer with Pulse, writes a small list
/// to its own sandbox container while Pulse runs: `Library/Caches/Oriv Pulse/web-processes.json`,
/// `{"version":1,"processes":[{"pid":123,"sites":["github.com"]}]}`. macOS lets same-developer apps
/// read it without asking. Pulse reads it only for apps whose own content processes it is showing,
/// re-reads it only when it changes, and keeps the names in memory only, never in history.
struct BrowserSites {
    static let webContentName = "com.apple.WebKit.WebContent"
    static let relativePath = "Data/Library/Caches/Oriv Pulse/web-processes.json"
    /// A list for hundreds of tabs is a few kilobytes; anything far bigger isn't this file.
    static let maximumFileSize = 256 * 1024

    private struct Cached {
        var modified: Date
        var sites: [Int32: [String]]
    }

    private let containers: String
    private var cache: [String: Cached] = [:]

    init(home: String = NSHomeDirectory()) {
        containers = home + "/Library/Containers/"
    }

    /// Process identifier → sites, or nil when the app shares nothing (most apps).
    mutating func sites(forBundleID bundleID: String) -> [Int32: [String]]? {
        guard !bundleID.isEmpty, !bundleID.contains("/"), bundleID != ".", bundleID != ".." else { return nil }
        let path = containers + bundleID + "/" + Self.relativePath
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let modified = attributes[.modificationDate] as? Date,
              let size = attributes[.size] as? Int, size <= Self.maximumFileSize else {
            cache[bundleID] = nil
            return nil
        }
        if let cached = cache[bundleID], cached.modified == modified { return cached.sites }
        guard let data = FileManager.default.contents(atPath: path), let sites = Self.parse(data) else {
            cache[bundleID] = nil
            return nil
        }
        cache[bundleID] = Cached(modified: modified, sites: sites)
        return sites
    }

    static func parse(_ data: Data) -> [Int32: [String]]? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["version"] as? Int == 1, let processes = object["processes"] as? [[String: Any]] else { return nil }
        var result: [Int32: [String]] = [:]
        for process in processes.prefix(2000) {
            guard let pid = (process["pid"] as? NSNumber)?.int32Value, pid > 0,
                  let sites = process["sites"] as? [String] else { continue }
            let valid = sites.prefix(50).filter(isHostName)
            if !valid.isEmpty { result[pid] = valid }
        }
        return result
    }

    /// Host names only (letters, digits, dots, hyphens, IDNA "xn--"), so the file can't inject
    /// anything else into the interface.
    static func isHostName(_ value: String) -> Bool {
        (1...253).contains(value.utf8.count) && value.utf8.allSatisfy { byte in
            (byte >= 0x61 && byte <= 0x7A) || (byte >= 0x30 && byte <= 0x39) || byte == 0x2E || byte == 0x2D
                || (byte >= 0x41 && byte <= 0x5A)
        }
    }

    /// A content process the browser didn't list. Browsers never share private tabs or their own
    /// pages, and WebKit keeps a spare process ready for the next tab.
    static let notListed = "No website: start page, private tab or spare"

    /// The detail for one of a browser's content processes, or nil when the browser shares nothing.
    /// A browser that shares lists every regular tab, so a process it leaves out shows something else.
    static func detail(pid: Int32, shared: [Int32: [String]]?) -> String? {
        guard let shared else { return nil }
        return shared[pid].map(label) ?? notListed
    }

    /// "github.com, youtube.com" or, for many tabs, "github.com, youtube.com +3".
    static func label(_ sites: [String]) -> String {
        let shown = sites.prefix(2).joined(separator: ", ")
        return sites.count > 2 ? "\(shown) +\(sites.count - 2)" : shown
    }
}
