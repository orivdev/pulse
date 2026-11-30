import Foundation

/// Rules for grouping processes into apps and classifying them.
public enum AppAttribution {
    /// The outermost `.app` bundle containing `path`, so nested helper apps
    /// (`Chrome.app/…/Google Chrome Helper.app/…`) resolve to the parent app.
    public static func outermostAppBundle(in path: String) -> String? {
        if let range = path.range(of: ".app/") {
            return String(path[..<range.lowerBound]) + ".app"
        }
        return path.hasSuffix(".app") ? path : nil
    }

    private static let systemPrefixes = [
        "/System/", "/usr/", "/bin/", "/sbin/", "/Library/Apple/", "/private/var/db/",
        "/Library/Developer/CommandLineTools/",
    ]

    public static func isSystemPath(_ path: String?) -> Bool {
        guard let path else { return true }
        return systemPrefixes.contains { path.hasPrefix($0) }
    }

    /// Key for a process group that has no app bundle.
    public static func executableKey(path: String?, name: String) -> String {
        "exe:" + (path ?? name)
    }

    /// Readable name for a bare executable. Tools installed as version-numbered files
    /// (`…/claude/versions/2.1.3`) are shown as "claude 2.1.3" rather than just the version.
    public static func executableName(path: String?, fallback: String) -> String {
        guard let path else { return fallback }
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent
        guard let first = name.first, first.isNumber else { return name }
        var parent = url.deletingLastPathComponent()
        if ["versions", "bin", "libexec"].contains(parent.lastPathComponent) { parent.deleteLastPathComponent() }
        let owner = parent.lastPathComponent
        return owner.isEmpty || owner == "/" ? name : "\(owner) \(name)"
    }

    public static func displayName(forBundleAt path: String, info: [String: Any]?) -> String {
        if let name = info?["CFBundleDisplayName"] as? String, !name.isEmpty { return name }
        if let name = info?["CFBundleName"] as? String, !name.isEmpty { return name }
        let file = (path as NSString).lastPathComponent
        return file.hasSuffix(".app") ? String(file.dropLast(4)) : file
    }
}

/// Processes whose loss would end the user's session or destabilise macOS.
public enum ProcessGuard {
    public static let protectedNames: Set<String> = [
        "kernel_task", "launchd", "WindowServer", "loginwindow", "logd", "opendirectoryd",
        "securityd", "coreservicesd", "launchservicesd", "runningboardd", "cfprefsd",
        "distnoted", "notifyd", "configd", "powerd", "UserEventAgent", "syspolicyd",
        "trustd", "diskarbitrationd", "fseventsd", "watchdogd", "kextd", "kernelmanagerd",
    ]

    public static func restriction(pid: Int32, uid: UInt32, name: String,
                                   currentUID: UInt32, ownPID: Int32) -> ControlRestriction {
        if pid == ownPID { return .isSelf }
        if pid <= 1 || protectedNames.contains(name) { return .protectedSystem }
        if uid != currentUID { return .otherUser }
        return .none
    }

    public enum SignalError: LocalizedError, Equatable {
        case notRunning
        case replaced
        case restricted(ControlRestriction)
        case failed(Int32)

        public var errorDescription: String? {
            switch self {
            case .notRunning: "The process has already quit."
            case .replaced: "The process changed since it was selected, so nothing was quit."
            case let .restricted(reason): reason.explanation ?? "This process can't be quit."
            case let .failed(code): "macOS refused to quit the process (\(String(cString: strerror(code))))."
            }
        }
    }

    /// Sends SIGTERM (quit) or SIGKILL (force quit) after confirming the PID still
    /// belongs to the same process instance, so a reused PID is never signalled.
    public static func signal(_ key: ProcessKey, force: Bool) throws(SignalError) {
        guard let start = ProcessEnumerator.startMicros(of: key.pid) else { throw .notRunning }
        guard start == key.startTime else { throw .replaced }
        guard kill(key.pid, force ? SIGKILL : SIGTERM) == 0 else {
            let code = errno
            if code == ESRCH { throw .notRunning }
            throw .failed(code)
        }
    }

    public static func isRunning(_ key: ProcessKey) -> Bool {
        ProcessEnumerator.startMicros(of: key.pid) == key.startTime
    }
}
