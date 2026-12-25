import Observation
import Sparkle
import SwiftUI

/// Sparkle updates from oriv.dev. Only Release builds have a feed URL; Debug builds, tests and
/// snapshot runs never create an updater or connect to anything.
///
/// The only request is for `https://oriv.dev/pulse/appcast.xml` (and, when there is an update, the
/// download it names). Sparkle's system profile is off, so the request carries no hardware details,
/// only the app's name and version in the User-Agent.
@MainActor @Observable final class Updater {
    static let shared = Updater()

    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    @ObservationIgnored private let updaterDelegate = OfflineGuard()
    @ObservationIgnored private let userDriverDelegate = GentleReminders()
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    private(set) var canCheckForUpdates = false
    private(set) var lastCheck: Date?

    var isAvailable: Bool { controller != nil }

    private init() {
        let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        guard !feed.isEmpty, !key.isEmpty, !OrivPulseApp.isSnapshotRun else {
            controller = nil
            return
        }
        // Sparkle asks before its first automatic check (on the second launch), so nothing is sent
        // until the person agrees or turns checking on in Settings.
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: updaterDelegate,
                                                      userDriverDelegate: userDriverDelegate)
        self.controller = controller
        let updater = controller.updater
        // Sparkle changes these on the main thread.
        let onChange: @Sendable (SPUUpdater, Any) -> Void = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        observations = [
            updater.observe(\.canCheckForUpdates, changeHandler: onChange),
            updater.observe(\.lastUpdateCheckDate, changeHandler: onChange),
            updater.observe(\.automaticallyChecksForUpdates, changeHandler: onChange),
            updater.observe(\.automaticallyDownloadsUpdates, changeHandler: onChange),
        ]
        refresh()
    }

    private func refresh() {
        guard let updater = controller?.updater else { return }
        if canCheckForUpdates != updater.canCheckForUpdates { canCheckForUpdates = updater.canCheckForUpdates }
        if lastCheck != updater.lastUpdateCheckDate { lastCheck = updater.lastUpdateCheckDate }
        if automaticallyChecks != updater.automaticallyChecksForUpdates { automaticallyChecks = updater.automaticallyChecksForUpdates }
        if automaticallyDownloads != updater.automaticallyDownloadsUpdates { automaticallyDownloads = updater.automaticallyDownloadsUpdates }
    }

    func checkForUpdates() { controller?.checkForUpdates(nil) }

    /// Mirrors Sparkle's preference. Off means Pulse never connects to the internet on its own.
    var automaticallyChecks = false {
        didSet {
            guard let updater = controller?.updater, updater.automaticallyChecksForUpdates != automaticallyChecks else { return }
            updater.automaticallyChecksForUpdates = automaticallyChecks
        }
    }

    /// Download updates in the background and install them when Pulse quits.
    var automaticallyDownloads = false {
        didSet {
            guard let updater = controller?.updater, updater.automaticallyDownloadsUpdates != automaticallyDownloads else { return }
            updater.automaticallyDownloadsUpdates = automaticallyDownloads
        }
    }
}

/// Refuses every update check, scheduled or asked for, while Offline mode is on. Sparkle asks before it
/// connects, so nothing leaves the Mac.
private final class OfflineGuard: NSObject, SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard UserDefaults.standard.bool(forKey: PulseSettings.Keys.offlineMode) else { return }
        throw NSError(domain: "dev.oriv.pulse", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Oriv Pulse is in Offline mode.",
            NSLocalizedRecoverySuggestionErrorKey: "Turn it off in Settings ▸ Privacy to check for updates.",
        ])
    }
}

/// Pulse often runs from the menu bar with no window. Sparkle's gentle reminders let it show a
/// scheduled update without stealing focus from the app the person is using.
private final class GentleReminders: NSObject, SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }
}

/// "Check for Updates…" in the Oriv Pulse menu, present only in builds that can update.
struct CheckForUpdatesCommand: Commands {
    @State private var updater = Updater.shared

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            if updater.isAvailable {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            }
        }
    }
}
