import Darwin
import Foundation

/// What a process is doing, from its command line and working folder: "Renderer" or "Network" for a
/// browser or Electron helper, "node vite" in "~/Projects/site" for a command an app started.
///
/// Only processes owned by the current user can be read; macOS doesn't share other users' command
/// lines without admin rights. Nothing here is stored in history: arguments can contain private
/// details, so only the short description derived from them is kept, and only in memory.
public enum ProcessDetails {
    /// Command-line arguments (not the environment) of a process the current user owns.
    static func arguments(of pid: Int32) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = argumentMax
        // Uninitialised memory: the kernel writes only what the process's arguments need,
        // so the untouched pages never cost real memory.
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
        defer { buffer.deallocate() }
        guard sysctl(&mib, 3, buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        return parseArguments(UnsafeRawBufferPointer(start: buffer, count: size))
    }

    private static let argumentMax: Int = {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("kern.argmax", &value, &size, nil, 0) == 0 && value > 0 ? Int(value) : 1 << 20
    }()

    /// KERN_PROCARGS2 layout: argc, the executable path, padding, then argc NUL-terminated strings
    /// (followed by the environment, which is ignored).
    static func parseArguments(_ raw: UnsafeRawBufferPointer) -> [String]? {
        guard raw.count > MemoryLayout<Int32>.size else { return nil }
        let argc = Int(raw.loadUnaligned(as: Int32.self))
        guard argc > 0, argc < 4096 else { return nil }
        var index = MemoryLayout<Int32>.size
        while index < raw.count, raw[index] != 0 { index += 1 } // executable path
        while index < raw.count, raw[index] == 0 { index += 1 } // padding
        var result: [String] = []
        result.reserveCapacity(min(argc, 16))
        while result.count < argc, index < raw.count {
            let start = index
            while index < raw.count, raw[index] != 0 { index += 1 }
            result.append(String(decoding: UnsafeRawBufferPointer(rebasing: raw[start..<index]), as: UTF8.self))
            index += 1
        }
        return result.isEmpty ? nil : result
    }

    static func workingDirectory(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        // App data folders (~/Library/…) and temporary folders are where macOS starts background
        // helpers, not folders the user is working in.
        guard !path.isEmpty, path != "/", !path.hasPrefix(home + "/Library"), !path.hasPrefix("/private/var"),
              !path.hasPrefix("/var/") else { return nil }
        return path
    }

    // MARK: Describing

    /// A few words saying what the process is, or nil when the name already says it all.
    public static func describe(arguments: [String], isInAppBundle: Bool) -> String? {
        if let role = chromiumRole(arguments) { return role }
        guard let first = arguments.first else { return nil }
        if isInAppBundle {
            // An app running a script with its bundled runtime (Electron apps often do).
            guard arguments.count > 1, [".js", ".mjs", ".cjs"].contains(where: arguments[1].hasSuffix) else { return nil }
            return scriptName(arguments[1])
        }
        let program = basename(first)
        if interpreters.contains(program) || program.hasPrefix("python") {
            guard let scriptIndex = arguments.dropFirst().firstIndex(where: { !$0.hasPrefix("-") }) else { return nil }
            let script = scriptName(arguments[scriptIndex])
            let words = subcommands(arguments[(scriptIndex + 1)...])
            return ([program, script] + words).joined(separator: " ")
        }
        let words = subcommands(arguments.dropFirst())
        return words.isEmpty ? nil : ([program] + words).joined(separator: " ")
    }

    /// What a macOS or WebKit helper does for the app it works for, by executable name. Apps start
    /// these through macOS, so their names ("com.apple.WebKit.GPU") don't say what they are.
    /// - Parameter forApp: whether the helper is attributed to an app rather than to macOS itself.
    public static func systemHelper(name: String, path: String?, forApp: Bool) -> String? {
        if let known = systemHelperNames[name] { return known }
        // Any other XPC service macOS started on an app's behalf.
        guard forApp, let path, path.hasPrefix("/System/") || path.hasPrefix("/usr/"), path.contains(".xpc/") else { return nil }
        return "macOS helper"
    }

    static let systemHelperNames: [String: String] = [
        "com.apple.WebKit.WebContent": "Web page",
        "com.apple.WebKit.WebContent.CaptivePortal": "Web page",
        "com.apple.WebKit.Networking": "Web networking",
        "com.apple.WebKit.GPU": "Web graphics and media",
        "com.apple.WebKit.Model": "Web 3D models",
        "com.apple.WebKit.WebAuthn": "Web passkeys",
        "com.apple.audio.SandboxHelper": "macOS audio helper",
        "com.apple.SafariPlatformSupport.Helper": "macOS web support helper",
        "ThemeWidgetControlViewService": "macOS controls drawn for the app",
    ]

    static let interpreters: Set<String> = ["node", "bun", "deno", "ruby", "perl", "php", "java", "uv", "npx", "tsx"]

    /// Chromium and Electron helpers name their job in `--type=` (and utilities in `--utility-sub-type=`).
    static func chromiumRole(_ arguments: [String]) -> String? {
        guard let type = value(of: "--type=", in: arguments) else { return nil }
        switch type {
        case "renderer":
            return arguments.contains("--extension-process") ? "Extension" : "Renderer"
        case "gpu-process": return "GPU"
        case "crashpad-handler": return "Crash reporter"
        case "zygote": return "Process launcher"
        case "ppapi", "plugin": return "Plugin"
        case "utility":
            guard let service = value(of: "--utility-sub-type=", in: arguments) else { return "Utility" }
            return utilityNames[service] ?? readableService(service)
        default: return nil
        }
    }

    static let utilityNames: [String: String] = [
        "network.mojom.NetworkService": "Network",
        "storage.mojom.StorageService": "Storage",
        "audio.mojom.AudioService": "Audio",
        "video_capture.mojom.VideoCaptureService": "Camera",
        "data_decoder.mojom.DataDecoderService": "Data decoder",
        "node.mojom.NodeService": "Node.js",
        "on_device_model.mojom.OnDeviceModelService": "On-device AI",
        "proxy_resolver.mojom.ProxyResolverFactory": "Proxy resolver",
        "printing.mojom.PrintBackendService": "Printing",
        "media.mojom.CdmServiceBroker": "Media playback",
        "media.mojom.MediaFoundationServiceBroker": "Media playback",
    ]

    /// "chrome.mojom.UtilWin" → "Util win"; keeps unknown services readable.
    static func readableService(_ service: String) -> String {
        let parts = service.split(separator: ".")
        let last = parts.count >= 3 ? parts[parts.count - 1] : parts.first ?? Substring(service)
        let name = last.replacingOccurrences(of: "Service", with: "").replacingOccurrences(of: "_", with: " ")
        return name.isEmpty ? "Utility" : name.prefix(1).uppercased() + name.dropFirst()
    }

    private static func value(of prefix: String, in arguments: [String]) -> String? {
        arguments.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }

    private static func basename(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    /// "…/node_modules/vite/bin/vite.js" → "vite"; "…/npm/bin/npm-cli.js" → "npm";
    /// "…/@scope/tool/dist/index.js" → "tool".
    static func scriptName(_ path: String) -> String {
        let components = path.split(separator: "/").map(String.init)
        guard var name = components.last else { return path }
        for suffix in [".js", ".mjs", ".cjs", ".ts", ".py", ".rb"] where name.hasSuffix(suffix) {
            name.removeLast(suffix.count)
        }
        if name.hasSuffix("-cli") { name.removeLast(4) }
        if ["index", "main", "cli", "__main__", "run", "start"].contains(name) {
            // The package or folder says more than a generic entry-point name.
            let folders = components.dropLast().filter { !["bin", "dist", "lib", "build", "src", "out"].contains($0) }
            if let folder = folders.last { name = folder }
        }
        return name
    }

    /// Up to two plain words after the program, such as "run dev" or "build". Anything that could be
    /// a path, a value or a secret (slashes, "=", long strings) ends the list.
    static func subcommands<C: Collection>(_ arguments: C) -> [String] where C.Element == String {
        var words: [String] = []
        for argument in arguments {
            guard words.count < 2, !argument.hasPrefix("-"), (1...20).contains(argument.count),
                  argument.allSatisfy({ $0.isLetter || $0 == "-" || $0 == ":" || $0 == "_" }),
                  argument.first?.isLetter == true else { break }
            words.append(argument)
        }
        return words
    }

    private static let home = NSHomeDirectory()

    /// "/Users/me/Projects/site" → "~/Projects/site".
    public static func abbreviatingHome(_ path: String) -> String {
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }
}
