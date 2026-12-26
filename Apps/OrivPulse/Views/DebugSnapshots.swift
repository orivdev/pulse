#if DEBUG
import AppKit
import PulseDesign
import SwiftUI

/// `--snapshot <folder>`: renders every screen to PNG in an invisible window, then quits.
/// Used to review the UI without taking over the screen. Debug builds only.
@MainActor
enum DebugSnapshots {
    static func run(model: PulseModel, to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSApp.setActivationPolicy(.accessory)
        // The window is parked off-screen (and the display may be asleep), so macOS reports it as hidden
        // and Pulse would stop refreshing figures. Count the capture itself as something on screen.
        model.setVisible(true, surface: "snapshot")
        Task {
            // Hide the main window as soon as it exists, and let a few samples (and a history minute) arrive.
            // Park the window off-screen (it still renders) so the person at the Mac isn't disturbed.
            for attempt in 0..<40 {
                if let window = mainWindow() {
                    park(window, size: windowSize)
                } else if attempt == 8 {
                    model.openWindowAction?(WindowID.main) // macOS doesn't open it when launched from a script
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard let window = mainWindow() else { return NSApp.terminate(nil) }
            try? await Task.sleep(for: .seconds(6))

            // `--appearance light` or `dark` captures just one.
            let arguments = ProcessInfo.processInfo.arguments
            let only = arguments.firstIndex(of: "--appearance").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
            // `--contrast` captures with Increase Contrast's appearances, without changing the Mac's setting.
            let isHighContrast = arguments.contains("--contrast")
            for isDark in [false, true] where only == nil || (only == "dark") == isDark {
                let suffix = isDark ? "dark" : "light"
                let appearance: NSAppearance.Name = switch (isDark, isHighContrast) {
                case (false, false): .aqua
                case (true, false): .darkAqua
                case (false, true): .accessibilityHighContrastAqua
                case (true, true): .accessibilityHighContrastDarkAqua
                }
                // Set app-wide, as system dark mode does. Setting only the window's appearance left
                // SwiftUI content light in earlier captures.
                NSApp.appearance = NSAppearance(named: appearance)
                window.appearance = NSAppearance(named: appearance)
                try? await Task.sleep(for: .seconds(1))
                let screens: [(String, SidebarItem, ActivityMode)] = [
                    ("overview", .overview, .apps), ("apps", .activity, .apps), ("processes", .activity, .processes),
                    ("power", .power, .apps), ("history", .history, .apps), ("insights", .insights, .apps),
                    ("storage", .storage, .apps),
                ]
                for (name, section, mode) in screens {
                    model.section = section
                    model.activityMode = mode
                    if name == "apps" {
                        model.selectedAppKey = model.snapshot.apps.filter { $0.kind == .app }
                            .max { $0.memoryBytes < $1.memoryBytes }?.key
                    }
                    if name == "storage", model.storage.lastScan == nil {
                        try? await Task.sleep(for: .seconds(1))
                        capture(window, to: folder.appending(path: "storage-start-\(suffix).png"))
                        model.storage.scan()
                        while model.storage.isScanning { try? await Task.sleep(for: .milliseconds(200)) }
                    }
                    try? await Task.sleep(for: .seconds(2))
                    capture(window, to: folder.appending(path: "\(name)-\(suffix).png"))
                    if ["processes", "history", "storage"].contains(name) {
                        model.selectsForCapture = true
                        try? await Task.sleep(for: .seconds(2))
                        capture(window, to: folder.appending(path: "\(name)-selected-\(suffix).png"))
                        model.selectsForCapture = false
                    }
                }
                render(MenuBarPanel().environment(model).environment(model.settings), width: PulseLayout.menuBarPanelWidth, appearance: appearance,
                       to: folder.appending(path: "menubar-\(suffix).png"))
                for isWide in [false, true] {
                    render(MacStatusView(reading: .placeholder, isWide: isWide).padding(16).frame(height: 164),
                           width: isWide ? 344 : 164, appearance: appearance,
                           to: folder.appending(path: "widget-\(isWide ? "medium" : "small")-\(suffix).png"))
                }
                render(OnboardingView().environment(model).environment(model.settings), width: 520, appearance: appearance,
                       to: folder.appending(path: "onboarding-\(suffix).png"))
                render(SettingsView().environment(model).environment(model.settings), width: 560, appearance: appearance,
                       to: folder.appending(path: "settings-\(suffix).png"))
                render(PrivacySettings().environment(model).environment(model.settings).frame(height: 640), width: 560,
                       appearance: appearance, to: folder.appending(path: "settings-privacy-\(suffix).png"))
                render(HStack { Text("\(Image("MenuBarIcon")) \(Image(nsImage: MenuBarGraph.image(MenuBarGraph.sample)))") }
                        .font(.system(size: 13)).padding(8), width: 120, appearance: appearance,
                       to: folder.appending(path: "menubar-graph-\(suffix).png"))
                render(HStack { Text("\(Image("MenuBarIcon")) \(Image(nsImage: StackedReading.image(cpu: "14%", memory: "78%")))") }
                        .font(.system(size: 13)).padding(8), width: 120, appearance: appearance,
                       to: folder.appending(path: "menubar-stacked-\(suffix).png"))
            }
            let latest = model.latest
            SampleHistory.removeTemporaryStore()
            print("Last reading: \(latest.date), baseline \(latest.isBaseline), CPU \(latest.system.cpu.total), minutes seen \(model.live.count)")
            NSApp.appearance = nil
            NSApp.terminate(nil)
        }
    }

    /// `--memory-test <times>`: opens the window, visits every screen and closes it again, printing Pulse's
    /// memory each time. It should level off, not keep growing.
    static func measureMemory(model: PulseModel, times: Int) {
        NSApp.setActivationPolicy(.accessory)
        Task {
            try? await Task.sleep(for: .seconds(2))
            mainWindow()?.close()
            try? await Task.sleep(for: .seconds(4))
            print("start \(footprint()) MB, window exists \(mainWindow() != nil)")
            for time in 1...times {
                if let window = mainWindow() { window.orderFrontRegardless() } else { model.openWindowAction?(WindowID.main) }
                for _ in 0..<4 {
                    if let window = mainWindow() { park(window, size: windowSize) }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                model.setVisible(true, surface: "snapshot")
                for section in SidebarItem.allCases {
                    model.section = section
                    try? await Task.sleep(for: .milliseconds(900))
                }
                let open = footprint()
                model.section = .overview
                model.setVisible(false, surface: "snapshot")
                mainWindow()?.close()
                try? await Task.sleep(for: .seconds(5))
                print("\(time): open \(open) MB, closed \(footprint()) MB")
            }
            SampleHistory.removeTemporaryStore()
            NSApp.terminate(nil)
        }
    }

    /// What Activity Monitor's Memory column shows, in MB.
    private static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var size = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &size) }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_000_000) : -1
    }

    /// `--window 900x600` captures at another size.
    private static var windowSize: NSSize {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "--window"), index + 1 < arguments.count else { return NSSize(width: 1280, height: 820) }
        let parts = arguments[index + 1].split(separator: "x").compactMap { Double($0) }
        return parts.count == 2 ? NSSize(width: parts[0], height: parts[1]) : NSSize(width: 1280, height: 820)
    }

    private static func mainWindow() -> NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(WindowID.main) == true }
    }

    private static func park(_ window: NSWindow, size: NSSize) {
        window.setFrame(NSRect(x: -6000, y: 200, width: size.width, height: size.height + 52), display: true)
    }

    private static func render(_ view: some View, width: CGFloat, appearance: NSAppearance.Name, to url: URL) {
        let host = NSHostingView(rootView: view.frame(width: width).captureAccessibility())
        host.appearance = NSAppearance(named: appearance)
        let size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: size.width, height: size.height),
                              styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.setFrame(NSRect(x: -6000, y: 200, width: size.width, height: size.height), display: true)
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        capture(window, to: url)
        window.orderOut(nil)
    }

    /// `--accessibility`: writes what VoiceOver would read on each screen, and lists controls and images it
    /// couldn't name. It asks the way VoiceOver does, because SwiftUI only names its controls once an
    /// accessibility client asks. It doesn't replace listening with VoiceOver, but finds missing labels.
    private static func describe(_ window: NSWindow, to url: URL) {
        // The first questions switch accessibility on; the answers are complete a moment later.
        _ = AccessibilityReport.lines(windowSize: window.frame.size)
        RunLoop.main.run(until: Date().addingTimeInterval(0.7))
        let report = AccessibilityReport.text(AccessibilityReport.lines(windowSize: window.frame.size))
        try? report.write(to: url, atomically: true, encoding: .utf8)
    }

    private typealias WindowImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    /// Real GPU-rendered pixels of this window only, including Liquid Glass and charts. macOS lets an app
    /// capture its own windows without Screen Recording permission, but only through this older call, which
    /// the SDK no longer declares. ScreenCaptureKit would ask for permission.
    private static func capture(_ window: NSWindow, to url: URL) {
        if CommandLine.arguments.contains("--accessibility") { describe(window, to: url.deletingPathExtension().appendingPathExtension("txt")) }
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }
        let create = unsafeBitCast(symbol, to: WindowImage.self)
        // Only this window (8), without its shadow (1), at full resolution (8).
        guard let image = create(.null, 8, UInt32(window.windowNumber), 1 | 8)?.takeRetainedValue() else {
            print("Couldn't capture \(url.lastPathComponent)")
            return
        }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// Reads this app's windows through the accessibility API, as VoiceOver does. An app may read itself without
/// the Accessibility permission. macOS answers on the calling thread, so it has to be the main one.
@MainActor
private enum AccessibilityReport {
    struct Line { let role, name, value, help: String; let depth: Int }

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String {
        let result = value(element, attribute)
        return (result as? String) ?? (result as? NSNumber)?.stringValue ?? ""
    }

    private static func size(_ element: AXUIElement) -> CGSize {
        var size = CGSize.zero
        guard let result = value(element, kAXSizeAttribute), CFGetTypeID(result) == AXValueGetTypeID() else { return size }
        AXValueGetValue(result as! AXValue, .cgSize, &size)
        return size
    }

    static func lines(windowSize: CGSize) -> [Line] {
        let app = AXUIElementCreateApplication(getpid())
        AXUIElementSetMessagingTimeout(app, 3)
        let windows = value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        guard let window = windows.first(where: { size($0) == windowSize }) else {
            return [Line(role: "NO WINDOW", name: "\(windows.count) windows", value: "", help: "", depth: 0)]
        }
        var lines: [Line] = []
        let attributes = [kAXRoleAttribute, kAXSubroleAttribute, kAXDescriptionAttribute, kAXTitleAttribute, kAXTitleUIElementAttribute,
                          kAXValueAttribute, kAXValueDescriptionAttribute, kAXHelpAttribute, kAXChildrenAttribute]
        func walk(_ element: AXUIElement, _ depth: Int) {
            guard depth < 40, lines.count < 600 else { return }
            var copied: CFArray?
            AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, [], &copied)
            guard let values = copied as? [AnyObject], values.count == attributes.count else { return }
            func text(_ index: Int) -> String { (values[index] as? String) ?? (values[index] as? NSNumber)?.stringValue ?? "" }
            var name = text(2).isEmpty ? text(3) : text(2)
            if name.isEmpty, CFGetTypeID(values[4]) == AXUIElementGetTypeID() { name = string(values[4] as! AXUIElement, kAXValueAttribute) }
            lines.append(Line(role: text(1).isEmpty ? text(0) : "\(text(0)) (\(text(1)))", name: name,
                              value: text(5).isEmpty ? text(6) : text(5), help: text(7), depth: depth))
            // Long tables repeat the same row, so a few are enough.
            var rows = 0
            for child in values[8] as? [AXUIElement] ?? [] {
                if string(child, kAXRoleAttribute) == kAXRowRole { rows += 1; if rows > 8 { continue } }
                walk(child, depth + 1)
            }
        }
        walk(window, 0)
        return lines
    }

    static func text(_ lines: [Line]) -> String {
        let needsName = ["AXButton", "AXImage", "AXCheckBox", "AXPopUpButton", "AXMenuButton", "AXRadioButton", "AXTextField", "AXSlider", "AXLink"]
        let windowControls = ["AXCloseButton", "AXMinimizeButton", "AXFullScreenButton", "AXZoomButton"]
        let written = lines.map { (line: $0, text: String(repeating: "  ", count: min($0.depth, 14)) + "\($0.role) | \($0.name) | \($0.value) | \($0.help)") }
        let unnamed = written.filter { item in
            item.line.name.isEmpty && needsName.contains { item.line.role.hasPrefix($0) } && !windowControls.contains { item.line.role.contains($0) }
        }
        return "Elements \(lines.count), unnamed \(unnamed.count)\n\nUNNAMED\n" + unnamed.map(\.text).joined(separator: "\n")
            + "\n\nALL\n" + written.map(\.text).joined(separator: "\n")
    }
}

extension View {
    /// SwiftUI reads Increase Contrast from the Mac's setting, not the window's appearance, so `--contrast`
    /// sets it for thicker outlines and solid surfaces too. `--reduce-transparency` and
    /// `--reduce-motion` do the same for those settings.
    @ViewBuilder func captureAccessibility() -> some View {
        let arguments = CommandLine.arguments
        if ["--contrast", "--reduce-transparency", "--reduce-motion"].contains(where: arguments.contains) {
            transformEnvironment(\.self) { values in
                if arguments.contains("--contrast") { values._colorSchemeContrast = .increased }
                if arguments.contains("--reduce-transparency") { values._accessibilityReduceTransparency = true }
                if arguments.contains("--reduce-motion") { values._accessibilityReduceMotion = true }
            }
        } else {
            self
        }
    }
}
#endif
