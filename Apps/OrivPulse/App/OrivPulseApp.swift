import PulseDesign
import SwiftUI
import UserNotifications

@main
struct OrivPulseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model: PulseModel

    init() {
        let model = PulseModel()
        _model = State(initialValue: model)
        AppDelegate.model = model
        model.start()
    }

    /// `--background` starts in the menu bar only (used for energy benchmarks and scripted launches).
    static let startsInBackground = ProcessInfo.processInfo.arguments.contains("--background")
    /// `--snapshot <folder>` (Debug builds) renders every screen to PNG and quits.
    static let isSnapshotRun: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--snapshot") || ProcessInfo.processInfo.arguments.contains("--memory-test")
        #else
        false
        #endif
    }()

    private var launchBehavior: SceneLaunchBehavior {
        if Self.startsInBackground { return .suppressed }
        return model.settings.openWindowAtLaunch || !model.settings.hasCompletedOnboarding ? .presented : .suppressed
    }

    var body: some Scene {
        Window("Oriv Pulse", id: WindowID.main) {
            RootView()
                .environment(model)
                .environment(model.settings)
                #if DEBUG
                .captureAccessibility()
                #endif
        }
        .defaultSize(width: 1180, height: 780)
        .windowToolbarStyle(.unified)
        .defaultLaunchBehavior(launchBehavior)
        // The "Show the window when Oriv Pulse opens" setting decides, not window restoration.
        .restorationBehavior(.disabled)
        .commands {
            PulseCommands(model: model)
            CheckForUpdatesCommand()
        }

        MenuBarExtra {
            MenuBarPanel()
                .environment(model)
                .environment(model.settings)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(model)
                .environment(model.settings)
        }

        #if DEBUG
        Window("Design Gallery", id: WindowID.gallery) {
            DesignGallery()
        }
        .defaultLaunchBehavior(.suppressed)
        #endif
    }
}

struct PulseCommands: Commands {
    let model: PulseModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Divider()
            ForEach(Array(SidebarItem.allCases.enumerated()), id: \.element) { index, item in
                Button(item.title) { model.openMainWindow(section: item) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            }
        }
        CommandGroup(after: .toolbar) {
            Button(model.activityMode == .apps ? "Show Processes" : "Show Apps") {
                model.activityMode = model.activityMode == .apps ? .processes : .apps
                model.openMainWindow(section: .activity)
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
        }
        CommandGroup(after: .appSettings) {
            PauseMonitoringMenu(model: model)
        }
        #if DEBUG
        CommandGroup(after: .help) {
            Button("Design Gallery") { openWindow(id: WindowID.gallery) }
        }
        #endif
    }
}

/// Pause and resume, in the app menu and the menu bar panel's More menu.
struct PauseMonitoringMenu: View {
    let model: PulseModel

    var body: some View {
        if model.isMonitoringPaused {
            Button("Resume Monitoring") { model.resumeMonitoring() }
        } else {
            Menu("Pause Monitoring") {
                Button("For 1 Hour") { model.pauseMonitoring(for: 3600) }
                Button("For 4 Hours") { model.pauseMonitoring(for: 4 * 3600) }
                Button("Until I Resume") { model.pauseMonitoring() }
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    static weak var model: PulseModel?

    /// `kill`, `pkill` and installers send SIGTERM. Quitting normally instead saves the minutes not yet
    /// written to history and lets a downloaded update install.
    private var terminateSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        source.resume()
        terminateSignal = source
        NotificationCenter.default.addObserver(self, selector: #selector(sheetWillOpen),
                                               name: NSWindow.willBeginSheetNotification, object: nil)
        UNUserNotificationCenter.current().delegate = self
        NotificationManager.registerCategories()
        #if DEBUG
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--snapshot"),
           index + 1 < ProcessInfo.processInfo.arguments.count, let model = Self.model {
            DebugSnapshots.run(model: model, to: URL(fileURLWithPath: ProcessInfo.processInfo.arguments[index + 1]))
        }
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--memory-test"), let model = Self.model {
            let times = index + 1 < ProcessInfo.processInfo.arguments.count ? Int(ProcessInfo.processInfo.arguments[index + 1]) : nil
            DebugSnapshots.measureMemory(model: model, times: times ?? 5)
        }
        #endif
        if OrivPulseApp.startsInBackground {
            NSApp.setActivationPolicy(.accessory)
            for window in NSApp.windows where window.identifier?.rawValue.hasPrefix(WindowID.main) == true {
                window.close()
            }
        }
    }

    /// Pulse keeps monitoring from the menu bar after its window closes.
    /// macOS ignores a request to quit while a sheet is open, such as the welcome sheet. None of Pulse's
    /// sheets hold unsaved work, so let ⌘Q, updates, installers and logging out go ahead.
    @objc private func sheetWillOpen(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        // The sheet is attached just after this notification.
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated {
                for sheet in window.sheets { sheet.preventsApplicationTerminationWhenModal = false }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { Self.model?.openMainWindow() }
        return true
    }

    /// Save unsaved minutes, including the one in progress, before quitting. Never blocks quitting for
    /// more than two seconds, and doesn't depend on the main actor being free (quit can be requested
    /// from inside a task).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model = Self.model, let store = model.store else { return .terminateNow }
        let records = model.takePendingMinutes()
        guard !records.isEmpty else { return .terminateNow }
        Task.detached {
            try? await store.record(records)
            Self.replyToTerminate()
        }
        let timeout = Timer(timeInterval: 2, repeats: false) { _ in Self.replyToTerminate() }
        RunLoop.main.add(timeout, forMode: .common)
        return .terminateLater
    }

    /// Replies through the run loop, not the main dispatch queue: if quit was requested from inside a
    /// main-actor task, AppKit's wait loop runs nested in that task and the main queue can't drain.
    nonisolated private static func replyToTerminate() {
        RunLoop.main.perform(inModes: [.common, .modalPanel]) {
            MainActor.assumeIsolated { NSApp.reply(toApplicationShouldTerminate: true) }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        let appKey = response.notification.request.content.userInfo["appKey"] as? String
        await MainActor.run { AppDelegate.model?.handleNotificationAction(action, appKey: appKey) }
    }
}
