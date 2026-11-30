import Foundation
import Observation
import PulseCore

/// User preferences, persisted in UserDefaults on this Mac only.
@MainActor
@Observable
final class PulseSettings {
    enum MenuBarDisplay: String, CaseIterable, Identifiable {
        case cpuAndMemory, cpu, memory, iconOnly
        var id: String { rawValue }
        var title: String {
            switch self {
            case .cpuAndMemory: "CPU and memory"
            case .cpu: "CPU only"
            case .memory: "Memory only"
            case .iconOnly: "Icon only"
            }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    /// Seconds between samples.
    var sampleInterval: Double { didSet { defaults.set(sampleInterval, forKey: Keys.sampleInterval) } }
    var menuBarDisplay: MenuBarDisplay { didSet { defaults.set(menuBarDisplay.rawValue, forKey: Keys.menuBarDisplay) } }
    var hideDockIconWhenClosed: Bool { didSet { defaults.set(hideDockIconWhenClosed, forKey: Keys.hideDock) } }
    var openWindowAtLaunch: Bool { didSet { defaults.set(openWindowAtLaunch, forKey: Keys.openAtLaunch) } }
    var hasCompletedOnboarding: Bool { didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.onboarded) } }
    var recordHistory: Bool { didSet { defaults.set(recordHistory, forKey: Keys.recordHistory) } }
    var alertRules: AlertRules {
        didSet { defaults.set(try? JSONEncoder().encode(alertRules), forKey: Keys.alertRules) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        sampleInterval = defaults.object(forKey: Keys.sampleInterval) as? Double ?? 5
        menuBarDisplay = MenuBarDisplay(rawValue: defaults.string(forKey: Keys.menuBarDisplay) ?? "") ?? .cpuAndMemory
        hideDockIconWhenClosed = defaults.object(forKey: Keys.hideDock) as? Bool ?? true
        openWindowAtLaunch = defaults.object(forKey: Keys.openAtLaunch) as? Bool ?? true
        hasCompletedOnboarding = defaults.bool(forKey: Keys.onboarded)
        recordHistory = defaults.object(forKey: Keys.recordHistory) as? Bool ?? true
        alertRules = defaults.data(forKey: Keys.alertRules)
            .flatMap { try? JSONDecoder().decode(AlertRules.self, from: $0) } ?? AlertRules()
    }

    private enum Keys {
        static let sampleInterval = "sampleInterval"
        static let menuBarDisplay = "menuBarDisplay"
        static let hideDock = "hideDockIconWhenClosed"
        static let openAtLaunch = "openWindowAtLaunch"
        static let onboarded = "hasCompletedOnboarding"
        static let recordHistory = "recordHistory"
        static let alertRules = "alertRules"
    }
}
