import AppIntents
import PulseCore

/// Shortcuts, Siri and Spotlight actions. They run inside Oriv Pulse and use the readings it already has.
private enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case notReady, paused, noApp, cannotQuit(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady: "Oriv Pulse is still taking its first reading. Try again in a few seconds."
        case .paused: "Monitoring is paused in Oriv Pulse."
        case .noApp: "No open app was found."
        case let .cannotQuit(reason): "\(reason)"
        }
    }
}

/// The newest reading; right after launch, waits briefly for the first one with real figures.
@MainActor
private func currentReading() async throws -> (model: PulseModel, snapshot: Snapshot) {
    guard let model = AppDelegate.model else { throw IntentError.notReady }
    if model.isMonitoringPaused { throw IntentError.paused }
    for _ in 0..<40 where model.latest.isBaseline { try await Task.sleep(for: .milliseconds(500)) }
    guard !model.latest.isBaseline else { throw IntentError.notReady }
    return (model, model.latest)
}

enum UsageMetric: String, AppEnum {
    case cpu, memory, power

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Measure"
    static let caseDisplayRepresentations: [UsageMetric: DisplayRepresentation] = [
        .cpu: "CPU", .memory: "Memory", .power: "Power",
    ]

    @MainActor var rank: RankMetric {
        switch self {
        case .cpu: .cpu
        case .memory: .memory
        case .power: .energy
        }
    }
}

struct GetMacStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Mac Status"
    static let description = IntentDescription("Returns CPU, memory, memory pressure and free space as one line of text.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let system = try await currentReading().snapshot.system
        var parts = ["CPU \(PulseFormat.percent(system.cpu.total))",
                     "memory \(PulseFormat.bytes(system.memory.used)) of \(PulseFormat.bytes(system.memory.total))",
                     "memory pressure \(system.memory.pressure.label.lowercased())"]
        if let disk = system.disk { parts.append("\(PulseFormat.bytes(disk.free)) free") }
        let text = parts.joined(separator: ", ")
        return .result(value: text, dialog: "\(text)")
    }
}

struct GetTopAppIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Top App"
    static let description = IntentDescription("Returns the name of the open app using the most CPU, memory or power right now.")

    @Parameter(title: "Measure", default: .cpu) var metric: UsageMetric

    static var parameterSummary: some ParameterSummary { Summary("Get the app using the most \(\.$metric)") }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let apps = try await currentReading().snapshot.apps.filter { $0.kind == .app }
        guard let app = metric.rank.top(apps, limit: 1).first else { throw IntentError.noApp }
        return .result(value: app.name, dialog: "\(app.name) is using \(metric.rank.format(app)).")
    }
}

struct QuitTopAppIntent: AppIntent {
    static let title: LocalizedStringResource = "Quit Top App"
    static let description = IntentDescription("Asks the open app using the most CPU, memory or power to quit, after you confirm. It can still ask to save your work.")

    @Parameter(title: "Measure", default: .cpu) var metric: UsageMetric

    static var parameterSummary: some ParameterSummary { Summary("Quit the app using the most \(\.$metric)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (model, snapshot) = try await currentReading()
        let apps = snapshot.apps.filter { $0.kind == .app && $0.isControllable }
        guard let app = metric.rank.top(apps, limit: 1).first else { throw IntentError.noApp }
        try await requestConfirmation(dialog: "Quit \(app.name)? It's using \(metric.rank.format(app)).")
        let outcome = ProcessActions.quit(app: app, processes: model.processes(of: app), force: false)
        guard outcome.succeeded else { throw IntentError.cannotQuit(outcome.message) }
        return .result(dialog: "\(outcome.message)")
    }
}

struct SetMonitoringIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause or Resume Monitoring"
    static let description = IntentDescription("Pauses all measuring and recording in Oriv Pulse, or starts it again.")

    @Parameter(title: "Monitoring", default: false, displayName: Bool.IntentDisplayName(true: "On", false: "Paused")) var isOn: Bool

    static var parameterSummary: some ParameterSummary { Summary("Set monitoring to \(\.$isOn)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        if isOn { AppDelegate.model?.resumeMonitoring() } else { AppDelegate.model?.pauseMonitoring() }
        return .result()
    }
}

struct PulseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: GetMacStatusIntent(), phrases: ["How is my Mac doing in \(.applicationName)"],
                    shortTitle: "Mac Status", systemImageName: "gauge.with.dots.needle.33percent")
        AppShortcut(intent: GetTopAppIntent(), phrases: ["What's using my Mac in \(.applicationName)"],
                    shortTitle: "Top App", systemImageName: "square.grid.2x2")
        AppShortcut(intent: OpenPulseIntent(), phrases: ["Open \(.applicationName)"],
                    shortTitle: "Open Pulse", systemImageName: "waveform.path.ecg")
    }
}
