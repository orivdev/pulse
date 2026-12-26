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

    /// One IPv4 or IPv6 socket: where it connects to, as macOS reports it.
    public struct Connection: Sendable, Hashable, Identifiable {
        public var id: String { "\(transport) \(remote)" }
        /// "TCP" or "UDP".
        public let transport: String
        /// "93.184.216.34:443", or "Not connected" for a socket with no remote end (e.g. listening).
        public let remote: String

        public init(transport: String, remote: String) {
            self.transport = transport
            self.remote = remote
        }
    }

    /// Every IPv4/IPv6 socket the process has open right now, with its remote address.
    public static func connections(pid: Int32 = getpid()) -> [Connection] {
        var result: [Connection] = []
        forEachSocket(pid: pid) { info in
            let family = info.psi.soi_family
            guard family == AF_INET || family == AF_INET6 else { return }
            let isTCP = info.psi.soi_kind == Int32(SOCKINFO_TCP)
            let endpoint = isTCP ? info.psi.soi_proto.pri_tcp.tcpsi_ini : info.psi.soi_proto.pri_in
            result.append(Connection(transport: info.psi.soi_protocol == IPPROTO_TCP ? "TCP" : "UDP",
                                     remote: remoteAddress(endpoint) ?? "Not connected"))
        }
        return result
    }

    static func remoteAddress(_ endpoint: in_sockinfo) -> String? {
        let port = UInt16(bigEndian: UInt16(truncatingIfNeeded: endpoint.insi_fport))
        guard port != 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        var address = endpoint.insi_faddr
        let isIPv4 = endpoint.insi_vflag & UInt8(INI_IPV4) != 0
        let text: String? = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: UInt8.self, capacity: MemoryLayout<in6_addr>.size) { bytes in
                // An IPv4 address sits in the last four bytes of the 16-byte field.
                let source = isIPv4 ? UnsafeRawPointer(bytes + 12) : UnsafeRawPointer(bytes)
                guard inet_ntop(isIPv4 ? AF_INET : AF_INET6, source, &buffer, socklen_t(buffer.count)) != nil else { return nil }
                return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            }
        }
        guard let text else { return nil }
        return isIPv4 ? "\(text):\(port)" : "[\(text)]:\(port)"
    }

    private static func forEachSocket(pid: Int32, _ body: (socket_fdinfo) -> Void) {
        let bufferSize = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bufferSize > 0 else { return }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bufferSize) / stride + 8)
        let used = descriptors.withUnsafeMutableBytes { raw in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, raw.baseAddress, Int32(raw.count))
        }
        guard used > 0 else { return }
        for descriptor in descriptors.prefix(Int(used) / stride)
        where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size else { continue }
            body(info)
        }
    }

    public static func socketSummary(pid: Int32 = getpid()) -> SocketSummary {
        var summary = SocketSummary(internet: 0, local: 0)
        forEachSocket(pid: pid) { info in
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
    /// What a shell or interpreter was told to run, if the program is one.
    public let script: String?

    /// Shells and interpreters run many unrelated things, so a running `bash` says nothing about this item.
    public var isInterpreter: Bool {
        guard let program else { return false }
        let name = (program as NSString).lastPathComponent
        return ["sh", "bash", "zsh", "dash", "fish", "env", "node", "ruby", "perl", "osascript"].contains(name) || name.hasPrefix("python")
    }

    /// The path a running process must have to be this item, or `nil` when that can't be told from outside.
    public var identifyingProgram: String? { isInterpreter ? nil : program }

    public var displayName: String {
        if let appBundlePath {
            return ((appBundlePath as NSString).lastPathComponent as NSString).deletingPathExtension
        }
        if let script { return (script as NSString).lastPathComponent }
        if let program, !isInterpreter { return (program as NSString).lastPathComponent }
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
                items.append(item(from: plist, file: file, scope: scope))
            }
        }
        return items.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    static func item(from plist: [String: Any], file: URL, scope: StartupItem.Scope) -> StartupItem {
        let arguments = plist["ProgramArguments"] as? [String] ?? []
        let program = plist["Program"] as? String ?? arguments.first
        let keepAlive: Bool
        if let flag = plist["KeepAlive"] as? Bool { keepAlive = flag } else { keepAlive = plist["KeepAlive"] != nil }
        func make(script: String?) -> StartupItem {
            StartupItem(label: plist["Label"] as? String ?? file.deletingPathExtension().lastPathComponent,
                        program: program, plistPath: file.path, scope: scope,
                        runAtLoad: plist["RunAtLoad"] as? Bool ?? false, keepAlive: keepAlive,
                        appBundlePath: program.flatMap(AppAttribution.outermostAppBundle(in:)), script: script)
        }
        let item = make(script: nil)
        // Only a plain path to a script, never a command line (`bash -c "…"`), which could hold anything.
        guard item.isInterpreter, let script = arguments.dropFirst().first(where: { !$0.hasPrefix("-") }),
              script.hasPrefix("/"), !script.contains(" ") else { return item }
        return make(script: script)
    }
}
