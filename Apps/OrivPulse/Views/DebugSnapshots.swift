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
            for _ in 0..<40 {
                if let window = mainWindow() { park(window, size: NSSize(width: 1280, height: 820)) }
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard let window = mainWindow() else { return NSApp.terminate(nil) }
            try? await Task.sleep(for: .seconds(6))

            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let suffix = appearance == .aqua ? "light" : "dark"
                // Set app-wide, as system dark mode does. Setting only the window's appearance left
                // SwiftUI content light in earlier captures.
                NSApp.appearance = NSAppearance(named: appearance)
                window.appearance = NSAppearance(named: appearance)
                try? await Task.sleep(for: .seconds(1))
                let screens: [(String, SidebarItem, ActivityMode)] = [
                    ("overview", .overview, .apps), ("apps", .activity, .apps), ("processes", .activity, .processes),
                    ("power", .power, .apps), ("history", .history, .apps), ("insights", .insights, .apps),
                ]
                for (name, section, mode) in screens {
                    model.section = section
                    model.activityMode = mode
                    if name == "apps" {
                        model.selectedAppKey = model.snapshot.apps.filter { $0.kind == .app }
                            .max { $0.memoryBytes < $1.memoryBytes }?.key
                    }
                    try? await Task.sleep(for: .seconds(2))
                    capture(window, to: folder.appending(path: "\(name)-\(suffix).png"))
                }
                render(MenuBarPanel().environment(model).environment(model.settings), width: PulseLayout.menuBarPanelWidth, appearance: appearance,
                       to: folder.appending(path: "menubar-\(suffix).png"))
                render(OnboardingView().environment(model).environment(model.settings), width: 520, appearance: appearance,
                       to: folder.appending(path: "onboarding-\(suffix).png"))
                render(SettingsView().environment(model).environment(model.settings), width: 560, appearance: appearance,
                       to: folder.appending(path: "settings-\(suffix).png"))
                render(PrivacySettings().environment(model).environment(model.settings).frame(height: 640), width: 560,
                       appearance: appearance, to: folder.appending(path: "settings-privacy-\(suffix).png"))
                render(HStack { Text("\(Image("MenuBarIcon")) \(Image(nsImage: MenuBarGraph.image(MenuBarGraph.sample)))") }
                        .font(.system(size: 13)).padding(8), width: 120, appearance: appearance,
                       to: folder.appending(path: "menubar-graph-\(suffix).png"))
            }
            NSApp.appearance = nil
            model.quitPulse()
        }
    }

    private static func mainWindow() -> NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(WindowID.main) == true }
    }

    private static func park(_ window: NSWindow, size: NSSize) {
        window.setFrame(NSRect(x: -6000, y: 200, width: size.width, height: size.height + 52), display: true)
    }

    private static func render(_ view: some View, width: CGFloat, appearance: NSAppearance.Name, to url: URL) {
        let host = NSHostingView(rootView: view.frame(width: width))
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

    /// Uses the system screencapture tool on this window only (real GPU-rendered pixels, incl. Liquid Glass).
    private static func capture(_ window: NSWindow, to url: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-o", "-l", String(window.windowNumber), url.path]
        try? process.run()
        process.waitUntilExit()
    }
}
#endif
