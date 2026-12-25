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
        let host = NSHostingView(rootView: view.frame(width: width).captureContrast())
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

    private typealias WindowImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    /// Real GPU-rendered pixels of this window only, including Liquid Glass and charts. macOS lets an app
    /// capture its own windows without Screen Recording permission, but only through this older call, which
    /// the SDK no longer declares. ScreenCaptureKit would ask for permission.
    private static func capture(_ window: NSWindow, to url: URL) {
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

extension View {
    /// SwiftUI reads Increase Contrast from the Mac's setting, not the window's appearance, so `--contrast`
    /// sets it for thicker outlines and solid surfaces too.
    @ViewBuilder func captureContrast() -> some View {
        if CommandLine.arguments.contains("--contrast") {
            environment(\._colorSchemeContrast, .increased)
        } else {
            self
        }
    }
}
#endif
