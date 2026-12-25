import AppIntents

/// Opens Oriv Pulse. Shared by the app (Shortcuts, Spotlight) and the Control Center button.
struct OpenPulseIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Oriv Pulse"
    static let description = IntentDescription("Opens the Oriv Pulse window.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !PULSE_WIDGETS
        AppDelegate.model?.openMainWindow()
        #endif
        return .result()
    }
}
