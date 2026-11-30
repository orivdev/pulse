import Darwin
import Foundation

/// Lets Pulse report its own network activity, so the "no data leaves this Mac" promise
/// can be checked live inside the app (and independently with a firewall such as LuLu).
public enum PrivacyInspector {
    public struct SocketSummary: Sendable, Equatable {
        /// IPv4/IPv6 sockets: anything that could reach another machine.
        public var internet: Int
        /// Local Unix-domain sockets used for inter-process communication on this Mac.
        public var local: Int

        public init(internet: Int, local: Int) {
            self.internet = internet
            self.local = local
        }
    }

    public static func socketSummary(pid: Int32 = getpid()) -> SocketSummary {
        var summary = SocketSummary(internet: 0, local: 0)
        let bufferSize = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bufferSize > 0 else { return summary }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bufferSize) / stride + 8)
        let used = descriptors.withUnsafeMutableBytes { raw in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, raw.baseAddress, Int32(raw.count))
        }
        guard used > 0 else { return summary }
        for descriptor in descriptors.prefix(Int(used) / stride)
        where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size else { continue }
            switch info.psi.soi_family {
            case AF_INET, AF_INET6: summary.internet += 1
            default: summary.local += 1
            }
        }
        return summary
    }
}

/// A launch agent or daemon that starts automatically.
public struct StartupItem: Identifiable, Sendable, Hashable {
    public enum Scope: String, Sendable {
        case user = "This user"
        case allUsers = "All users"
        case system = "System daemon"
    }

    public var id: String { plistPath }
    public let label: String
    public let program: String?
    public let plistPath: String
    public let scope: Scope
    public let runAtLoad: Bool
    public let keepAlive: Bool
    /// The app bundle the program lives in, if any.
    public let appBundlePath: String?

    public var displayName: String {
        if let appBundlePath {
            return ((appBundlePath as NSString).lastPathComponent as NSString).deletingPathExtension
        }
        if let program { return (program as NSString).lastPathComponent }
        return label
    }
}

/// Reads launch agent/daemon property lists. Items registered through Login Items
/// (SMAppService) are managed by macOS and are listed in System Settings instead.
public enum StartupItemScanner {
    public static func scan(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [StartupItem] {
        let locations: [(URL, StartupItem.Scope)] = [
            (home.appending(path: "Library/LaunchAgents"), .user),
            (URL(fileURLWithPath: "/Library/LaunchAgents"), .allUsers),
            (URL(fileURLWithPath: "/Library/LaunchDaemons"), .system),
        ]
        var items: [StartupItem] = []
        for (directory, scope) in locations {
            let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.pathExtension == "plist" {
                guard let data = try? Data(contentsOf: file),
                      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
                else { continue }
                let program = plist["Program"] as? String ?? (plist["ProgramArguments"] as? [String])?.first
                let keepAlive: Bool
                if let flag = plist["KeepAlive"] as? Bool { keepAlive = flag } else { keepAlive = plist["KeepAlive"] != nil }
                items.append(StartupItem(
                    label: plist["Label"] as? String ?? file.deletingPathExtension().lastPathComponent,
                    program: program, plistPath: file.path, scope: scope,
                    runAtLoad: plist["RunAtLoad"] as? Bool ?? false, keepAlive: keepAlive,
                    appBundlePath: program.flatMap(AppAttribution.outermostAppBundle(in:))))
            }
        }
        return items.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }
}
