import AppKit
import Observation
import PulseCore
import PulseStore
import SwiftUI

enum SidebarItem: String, CaseIterable, Identifiable {
    case overview, activity, power, history, insights, storage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .activity: "Activity"
        case .power: "Power"
        case .history: "History"
        case .insights: "Insights"
        case .storage: "Storage"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.33percent"
        case .activity: "square.grid.2x2"
        case .power: "bolt"
        case .history: "clock.arrow.circlepath"
        case .insights: "stethoscope"
        case .storage: "internaldrive"
        }
    }
}

/// Activity shows apps (helpers grouped under their app) or every process.
enum ActivityMode: String, CaseIterable, Identifiable {
    case apps, processes
    var id: String { rawValue }
    var title: String { self == .apps ? "Apps" : "Processes" }
}

/// One point of the live (in-memory) system history used by sparklines.
struct LivePoint: Identifiable, Hashable {
    var id: Date { date }
    let date: Date
    let cpu: Double
    let memoryFraction: Double
    let networkIn: Double
    /// Estimated power of all readable apps, in watts.
    let energy: Double
    /// Whole-Mac power in watts from the battery's power meter, when the Mac has one.
    let power: Double?
}

/// The two numbers in the menu bar, compared at display precision to avoid needless redraws.
struct MenuBarReading: Equatable {
    let cpu: Double
    let memoryFraction: Double

    static func == (lhs: Self, rhs: Self) -> Bool {
        PulseFormat.wholePercent(lhs.cpu) == PulseFormat.wholePercent(rhs.cpu)
            && Int(lhs.memoryFraction * 100) == Int(rhs.memoryFraction * 100)
    }
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let isError: Bool
}

/// What a quit confirmation is about.
enum QuitTarget: Identifiable {
    case app(AppSample)
    case processes([ProcessSample])

    var id: String {
        switch self {
        case let .app(app): "app:" + app.key
        case let .processes(list): "procs:" + list.map { String($0.pid) }.joined(separator: ",")
        }
    }

    var title: String {
        switch self {
        case let .app(app): "Quit \u{201C}\(app.name)\u{201D}?"
        case let .processes(list) where list.count == 1: "Quit \u{201C}\(list[0].name)\u{201D}?"
        case let .processes(list): "Quit \(list.count) processes?"
        }
    }
}

/// The app's single source of truth: samples the Mac, records history, evaluates alerts.
@MainActor
@Observable
final class PulseModel {
    let settings = PulseSettings()
    let storage = StorageModel()

    /// The snapshot views display. Published only while some Pulse UI is on screen, so a hidden
    /// window costs nothing; `latest` always holds the newest reading.
    private(set) var snapshot: Snapshot = .empty
    /// Just what the menu bar shows, published only when the displayed text would change.
    private(set) var menuBarReading = MenuBarReading(cpu: 0, memoryFraction: 0)
    /// Rolling history for sparklines. Read alongside `snapshot`, so it needn't be observed itself.
    @ObservationIgnored private(set) var live: [LivePoint] = []
    /// Recent CPU per app key, for sparklines in the app inspector.
    @ObservationIgnored private(set) var appLive: [String: [Double]] = [:]
    @ObservationIgnored private(set) var latest: Snapshot = .empty
    private(set) var attention: [AttentionItem] = []
    private(set) var ownSockets = PrivacyInspector.SocketSummary(internet: 0, local: 0)
    /// Every internet connection Pulse itself has had open since it started, checked at each full scan.
    private(set) var connectionsSeen: [PrivacyInspector.Connection] = []
    /// Recent CPU readings for the menu bar graph, filled only while that option is chosen.
    private(set) var menuBarGraph: [Double] = []
    nonisolated static let menuBarGraphLength = 15
    /// Increments whenever a minute of history is written, so history views can reload.
    private(set) var historyRevision = 0
    private(set) var storeError: String?
    var toast: Toast?
    var section: SidebarItem? = .overview
    var activityMode: ActivityMode = .apps
    /// Activity ▸ Apps filter. Defaults to real apps, the view people want most of the time.
    var appFilter: KindFilter = .apps
    /// Activity ▸ Processes search text; set when jumping from an app to its processes.
    var processSearch = ""
    /// Selected app in Activity ▸ Apps; kept here so it survives switching sections.
    var selectedAppKey: String?
    /// Activity ▸ Apps sort order; kept here so a notice can open the list sorted by memory.
    var appSortOrder = [KeyPathComparator(\AppSample.cpuPercent, order: .reverse)]
    /// The inspector beside Activity's tables (⌘I), shared by Apps and Processes. It only appears while
    /// something is selected. Small windows remember their own choice, closed at first, so clicking a row
    /// doesn't squeeze the table.
    var showActivityInspector: Bool {
        get { isWindowNarrow ? showsInspectorWhenNarrow : showsInspectorWhenWide }
        set { if isWindowNarrow { showsInspectorWhenNarrow = newValue } else { showsInspectorWhenWide = newValue } }
    }
    private var showsInspectorWhenWide = true
    private var showsInspectorWhenNarrow = false
    var isWindowNarrow = false
    #if DEBUG
    /// Captures only: the current section selects something, so its inspector or selection bar shows.
    var selectsForCapture = false
    #endif
    /// True while a floating action bar sits at the bottom of the window, so toasts appear above it.
    var hasFloatingBar = false
    var quitTarget: QuitTarget?
    /// Set while the person has paused monitoring; `.distantFuture` means until they resume it.
    private(set) var monitoringPausedUntil: Date?
    var isMonitoringPaused: Bool { monitoringPausedUntil != nil }
    /// The latest stretch in which macOS didn't let Pulse run, until it's dismissed.
    var systemPause: DateInterval?
    /// How many notices Overview shows; also the badge on Insights.
    var noticeCount: Int { attention.count + (systemPause == nil ? 0 : 1) }

    @ObservationIgnored let store: PulseStore?
    /// Set by any SwiftUI view that can open windows (the menu bar label, the main window).
    @ObservationIgnored var openWindowAction: ((String) -> Void)?
    @ObservationIgnored private let sampler = Sampler()
    @ObservationIgnored private var aggregator = MinuteAggregator()
    @ObservationIgnored private var evaluator = AlertEvaluator()
    @ObservationIgnored private var loop: Task<Void, Never>?
    /// The sleep between ticks; cancelling it runs the next tick right away.
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var lastFullScan: ContinuousClock.Instant?
    /// Total app energy from the latest full scan; light readings reuse it.
    @ObservationIgnored private var lastEnergy = 0.0
    @ObservationIgnored private var lastPower: Double?
    @ObservationIgnored private var lastScanWasForDisplay = false
    /// Finished minutes not yet written. Written in batches while no Pulse UI is visible.
    @ObservationIgnored private var pendingMinutes: [MinuteRecord] = []
    @ObservationIgnored private var pauseDetector = PauseDetector()
    @ObservationIgnored private var resumeTimer: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var visibleSurfaces = Set<String>()
    @ObservationIgnored private var guiAppCache: [Int32: GUIAppInfo]?
    @ObservationIgnored private var guiAppCacheDate = Date.distantPast

    static let liveWindow: TimeInterval = 15 * 60
    /// While no Pulse window or panel is on screen, every process is scanned this often. The menu bar
    /// keeps updating at the sample interval from a cheap whole-Mac reading. Per-process counters are
    /// cumulative, so the longer interval loses no accuracy in history averages.
    static let backgroundScanInterval: TimeInterval = 15
    /// Finished minutes are written in batches of this size while nothing is on screen.
    static let backgroundWriteBatch = 5

    init() {
        // `--section apps` opens on a given screen (handy for scripted screenshots and support).
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--section"), index + 1 < arguments.count {
            switch arguments[index + 1] {
            case "apps": section = .activity; activityMode = .apps
            case "processes": section = .activity; activityMode = .processes
            case "optimise": section = .insights
            case let name: section = SidebarItem(rawValue: name) ?? .overview
            }
        }
        do {
            // Debug builds (dev.oriv.pulse.debug), including --snapshot runs, keep their own
            // history so they can't lock or prune the installed app's.
            let isDebugBuild = Bundle.main.bundleIdentifier?.hasSuffix(".debug") == true
            let url = try PulseStore.defaultURL(folder: isDebugBuild ? "Oriv Pulse Debug" : "Oriv Pulse")
            #if DEBUG
            store = try PulseStore(url: SampleHistory.isRequested ? SampleHistory.temporaryStoreURL() : url)
            if SampleHistory.isRequested, let store {
                Task {
                    try? await SampleHistory.fill(store)
                    historyRevision += 1
                }
            }
            #else
            store = try PulseStore(url: url)
            #endif
        } catch {
            store = nil
            storeError = "History is unavailable: \(error.localizedDescription)"
        }
        applyRetention()
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pauseForSleep() }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resumeSampling() }
        })
        // The list of open apps only changes when one launches or quits.
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                // Keyed like the sampler keys apps: bundle ID, else bundle path.
                let launchedKey = name == NSWorkspace.didLaunchApplicationNotification && app?.activationPolicy == .regular
                    ? app?.bundleIdentifier ?? app?.bundleURL?.standardizedFileURL.path : nil
                MainActor.assumeIsolated {
                    self?.guiAppCache = nil
                    if let launchedKey { self?.recordLaunch(appKey: launchedKey) }
                }
            })
        }
    }

    // MARK: History settings

    /// Applies the "Keep history for" setting, removing anything older straight away.
    func applyRetention() {
        guard let store else { return }
        let days = settings.historyDays
        Task {
            do { try await store.setRetention(days: days) } catch { storeError = "Couldn't apply the history setting: \(error)" }
            historyRevision += 1
        }
    }

    /// App launches are rare, so each is written straight away rather than batched.
    private func recordLaunch(appKey: String) {
        guard settings.recordHistory, let store else { return }
        Task { try? await store.recordLaunch(appKey: appKey) }
    }

    // MARK: Visibility

    /// Views call this as they appear and disappear (window occluded, panel closed, …).
    func setVisible(_ visible: Bool, surface: String) {
        let wasVisible = !visibleSurfaces.isEmpty
        if visible { visibleSurfaces.insert(surface) } else { visibleSurfaces.remove(surface) }
        if !wasVisible, visible {
            publish(latest)
            // Show fresh figures (with thread counts) and the latest history at once.
            if !lastScanWasForDisplay || isScanStale(interval: settings.sampleInterval) { pause?.cancel() }
            if !pendingMinutes.isEmpty { Task { await writePendingMinutes() } }
        }
    }

    private func isScanStale(interval: TimeInterval) -> Bool {
        guard let lastFullScan else { return true }
        // Allow for timer tolerance so a scan isn't skipped by a few milliseconds.
        return ContinuousClock.now - lastFullScan >= .seconds(interval * 0.9)
    }

    /// The menu bar label shows numbers, so it needs a reading every sample interval.
    private var menuBarNeedsReadings: Bool { settings.menuBarDisplay != .iconOnly }

    private var isUIVisible: Bool { !visibleSurfaces.isEmpty }

    /// A baseline (the first sample, or the first after sleep) has no rates, and showing it would look like
    /// a Mac at 0%. The views keep "Measuring…" or the last real reading for the moment until the next one.
    private func publish(_ snapshot: Snapshot) {
        if !snapshot.isBaseline { self.snapshot = snapshot }
        ownSockets = PrivacyInspector.socketSummary()
    }

    // MARK: Sampling loop

    func start() {
        guard loop == nil, !isMonitoringPaused else { return }
        // Utility QoS lets macOS run sampling on efficiency cores.
        loop = Task(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.tick()
                if Task.isCancelled { return }
                await self.sleepUntilNextTick()
            }
        }
    }

    private func sleepUntilNextTick() async {
        let interval = isUIVisible || menuBarNeedsReadings
            ? settings.sampleInterval
            : max(Self.backgroundScanInterval, settings.sampleInterval)
        // A generous tolerance lets macOS coalesce Pulse's wake-ups with other timers.
        let tolerance = max(0.5, interval * 0.1)
        let sleeper = Task(priority: .utility) {
            _ = try? await Task.sleep(for: .seconds(interval), tolerance: .seconds(tolerance))
        }
        pause = sleeper
        await sleeper.value
        pause = nil
    }

    private func stop() {
        loop?.cancel()
        pause?.cancel()
        loop = nil
        pauseDetector.reset()
    }

    private func pauseForSleep() {
        guard !isMonitoringPaused else { return } // nothing is running, and its timer must survive sleep
        stop()
        Task { await flushHistory() }
        // macOS can announce sleep and then stay awake (something blocks it), and then there's no wake
        // notification. This clock stands still during real sleep, so it only runs out while awake.
        resumeTimer?.cancel()
        resumeTimer = Task {
            try? await Task.sleep(until: .now + .seconds(300), clock: SuspendingClock())
            if !Task.isCancelled { resumeSampling() }
        }
    }

    private func resumeSampling() {
        // While paused, the timer that ends the pause is the one running; leave it alone.
        guard !isMonitoringPaused else { return }
        resumeTimer?.cancel()
        Task {
            await sampler.reset()
            start()
        }
    }

    // MARK: Pausing

    /// Stops all measuring and recording, for `duration` or until `resumeMonitoring()`.
    func pauseMonitoring(for duration: TimeInterval? = nil) {
        stop()
        let until = duration.map { Date().addingTimeInterval($0) } ?? .distantFuture
        monitoringPausedUntil = until
        attention = []
        evaluator = AlertEvaluator()
        resumeTimer?.cancel()
        if let duration {
            resumeTimer = Task {
                // Wall-clock time, so an hour's pause isn't stretched by sleep.
                try? await Task.sleep(for: .seconds(duration), tolerance: .seconds(1), clock: .continuous)
                if !Task.isCancelled { resumeMonitoring() }
            }
        }
        Task { await flushHistory() }
    }

    func resumeMonitoring() {
        guard isMonitoringPaused else { return }
        monitoringPausedUntil = nil
        resumeSampling()
    }

    /// macOS froze Pulse (it does this to apps when memory runs out). Say so, and record it in History.
    private func noteSystemPause(_ interval: DateInterval) async {
        systemPause = interval
        guard settings.recordHistory else { return }
        try? await store?.addEvent(kind: "paused", appKey: nil, title: PauseText.title, message: PauseText.message(interval))
        historyRevision += 1
    }

    private func tick() async {
        if let interval = pauseDetector.check() { await noteSystemPause(interval) }
        let backgroundInterval = max(Self.backgroundScanInterval, settings.sampleInterval)
        guard isUIVisible || isScanStale(interval: backgroundInterval) else {
            await lightTick()
            return
        }
        lastScanWasForDisplay = isUIVisible
        // In the background, sampling runs at utility priority to save energy. On a very busy Mac that can wait
        // many seconds for its turn, so while someone is looking it runs at the priority of their request.
        let apps = guiApps(), forDisplay = isUIVisible
        let snapshot = await Task(priority: forDisplay ? .userInitiated : .utility) { [sampler] in
            await sampler.sample(guiApps: apps, forDisplay: forDisplay)
        }.value
        // A baseline has no rates yet, so the next tick scans again for real figures.
        lastFullScan = snapshot.isBaseline ? nil : .now
        latest = snapshot
        updateConnections()
        if !snapshot.isBaseline {
            updateMenuBar(cpu: snapshot.system.cpu.total, memoryFraction: snapshot.system.memory.usedFraction)
            lastEnergy = snapshot.apps.reduce(0) { $0 + $1.energyRate }
            lastPower = snapshot.system.power
            appendLive(date: snapshot.date, system: snapshot.system)
            appendAppLive(snapshot)
        }
        guard !snapshot.isBaseline else { return }
        if isUIVisible || self.snapshot.date == .distantPast { publish(snapshot) }

        let alerts = evaluator.evaluate(apps: snapshot.apps, pressure: snapshot.system.memory.pressure,
                                        disk: snapshot.system.disk, at: snapshot.date, rules: settings.alertRules)
        if attention != evaluator.attention { attention = evaluator.attention }
        for alert in alerts {
            NotificationManager.deliver(alert)
            let kind: String = switch alert.item.kind {
            case .sustainedCPU: "cpu"
            case .memoryPressure: "memory"
            case .lowStorage: "storage"
            }
            try? await store?.addEvent(kind: kind, appKey: alert.appKey, title: alert.item.title, message: alert.item.detail)
        }

        if settings.recordHistory, let record = aggregator.add(snapshot) {
            pendingMinutes.append(record)
            if isUIVisible || pendingMinutes.count >= Self.backgroundWriteBatch {
                await writePendingMinutes()
            }
        }
    }

    /// Between full scans while nothing is on screen: just the menu bar numbers and live points.
    private func lightTick() async {
        guard menuBarNeedsReadings else { return }
        let reading = await sampler.sampleSystem()
        guard !reading.isBaseline else { return }
        updateMenuBar(cpu: reading.stats.cpu.total, memoryFraction: reading.stats.memory.usedFraction)
        appendLive(date: Date(), system: reading.stats)
    }

    private func updateMenuBar(cpu: Double, memoryFraction: Double) {
        let reading = MenuBarReading(cpu: cpu, memoryFraction: memoryFraction)
        if settings.menuBarDisplay == .cpuGraph {
            var graph = menuBarGraph
            graph.append(cpu)
            if graph.count > Self.menuBarGraphLength { graph.removeFirst(graph.count - Self.menuBarGraphLength) }
            menuBarGraph = graph
            menuBarReading = reading
        } else {
            if !menuBarGraph.isEmpty { menuBarGraph = [] }
            if reading != menuBarReading { menuBarReading = reading }
        }
    }

    /// Pulse's own sockets: a quick look at its own file descriptors, nothing else.
    private func updateConnections() {
        let current = PrivacyInspector.connections()
        let new = current.filter { !connectionsSeen.contains($0) }
        if !new.isEmpty { connectionsSeen.append(contentsOf: new) }
    }

    private func writePendingMinutes() async {
        guard let store, !pendingMinutes.isEmpty else { return }
        let records = pendingMinutes
        pendingMinutes = []
        do {
            try await store.record(records)
            historyRevision += 1
            storeError = nil
        } catch {
            storeError = "Couldn't save history: \(error)"
        }
    }

    /// Hands over unsaved minutes, including the one in progress, without waiting (used while quitting).
    func takePendingMinutes() -> [MinuteRecord] {
        guard settings.recordHistory else { return [] }
        var records = pendingMinutes
        pendingMinutes = []
        if let current = aggregator.flush() { records.append(current) }
        return records
    }

    /// Saves unsaved minutes, including the one in progress (before sleep or quit).
    func flushHistory() async {
        if settings.recordHistory, let record = aggregator.flush() { pendingMinutes.append(record) }
        await writePendingMinutes()
    }

    private func appendLive(date: Date, system: SystemStats) {
        live.append(LivePoint(date: date, cpu: system.cpu.total, memoryFraction: system.memory.usedFraction,
                              networkIn: system.networkInRate, energy: lastEnergy,
                              power: lastPower))
        let cutoff = date.addingTimeInterval(-Self.liveWindow)
        if let first = live.firstIndex(where: { $0.date >= cutoff }), first > 0 { live.removeFirst(first) }
    }

    private func appendAppLive(_ snapshot: Snapshot) {
        let capacity = Int(Self.liveWindow / max(settings.sampleInterval, 1))
        var next: [String: [Double]] = [:]
        for app in snapshot.apps where app.cpuPercent > 0 || appLive[app.key] != nil {
            var values = appLive[app.key] ?? []
            values.append(app.cpuPercent)
            if values.count > capacity { values.removeFirst(values.count - capacity) }
            next[app.key] = values
        }
        appLive = next
    }

    private func guiApps() -> [Int32: GUIAppInfo] {
        // Also refresh periodically: an app can change activation policy without relaunching.
        if let guiAppCache, Date().timeIntervalSince(guiAppCacheDate) < 60 { return guiAppCache }
        var result: [Int32: GUIAppInfo] = [:]
        for app in NSWorkspace.shared.runningApplications {
            result[app.processIdentifier] = GUIAppInfo(
                pid: app.processIdentifier, name: app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? "App",
                bundleID: app.bundleIdentifier, bundlePath: app.bundleURL?.standardizedFileURL.path,
                isRegular: app.activationPolicy == .regular)
        }
        guiAppCache = result
        guiAppCacheDate = Date()
        return result
    }

    // MARK: Lookups

    /// Uses the newest reading so actions (e.g. from a notification) work while no UI is visible.
    func app(forKey key: String) -> AppSample? {
        (isUIVisible ? snapshot : latest).apps.first { $0.key == key }
    }

    func processes(of app: AppSample) -> [ProcessSample] {
        (isUIVisible ? snapshot : latest).processes.filter { $0.appKey == app.key }.sorted { $0.cpuPercent > $1.cpuPercent }
    }

    var ownUsage: ProcessSample? { snapshot.processes.first { $0.restriction == .isSelf } }

    // MARK: Actions

    func requestQuit(_ target: QuitTarget) { quitTarget = target }

    func perform(_ target: QuitTarget, force: Bool) {
        let result: ProcessActions.Outcome
        switch target {
        case let .app(app): result = ProcessActions.quit(app: app, processes: processes(of: app), force: force)
        case let .processes(list): result = ProcessActions.quit(processes: list, force: force)
        }
        show(Toast(message: result.message, isError: !result.succeeded))
    }

    func show(_ toast: Toast) {
        self.toast = toast
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if self.toast?.id == toast.id { self.toast = nil }
        }
    }

    func mute(appKey: String) {
        settings.alertRules.mutedAppKeys.insert(appKey)
    }

    func handleNotificationAction(_ action: String, appKey: String?) {
        switch action {
        case NotificationManager.actionQuit:
            if let appKey, let app = app(forKey: appKey) {
                let outcome = ProcessActions.quit(app: app, processes: processes(of: app), force: false)
                show(Toast(message: outcome.message, isError: !outcome.succeeded))
            }
        case NotificationManager.actionMute:
            if let appKey { mute(appKey: appKey) }
        default:
            if let appKey { showApp(appKey) } else { openMainWindow(section: .insights) }
        }
    }

    /// Opens Activity ▸ Apps with this app selected in the inspector.
    func showApp(_ key: String) {
        activityMode = .apps
        selectedAppKey = key
        if let app = app(forKey: key), !appFilter.includes(app.kind) { appFilter = .all }
        showActivityInspector = true
        openMainWindow(section: .activity)
    }

    /// Opens Activity ▸ Apps with the largest apps first, background ones included.
    func reviewMemory() {
        activityMode = .apps
        appFilter = .all
        appSortOrder = [KeyPathComparator(\AppSample.memoryBytes, order: .reverse)]
        openMainWindow(section: .activity)
    }

    /// Opens Activity ▸ Processes filtered to one app's processes.
    func showProcesses(of app: AppSample) {
        activityMode = .processes
        processSearch = app.name
        openMainWindow(section: .activity)
    }

    /// Quits Pulse. macOS refuses to quit while a sheet is open (such as first-run onboarding), so any
    /// open sheet is closed first.
    func quitPulse() {
        for window in NSApp.windows {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
        }
        NSApp.terminate(nil)
    }

    func openMainWindow(section: SidebarItem? = nil) {
        if let section { self.section = section }
        NSApp.setActivationPolicy(.regular)
        // SwiftUI derives the NSWindow identifier from the scene id (e.g. "main-AppWindow-1").
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix(WindowID.main) == true }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindowAction?(WindowID.main)
        }
        NSApp.activate()
    }

    func deleteHistory() async {
        do {
            try await store?.deleteAll()
            aggregator = MinuteAggregator()
            pendingMinutes = []
            historyRevision += 1
            show(Toast(message: "All history on this Mac was deleted.", isError: false))
        } catch {
            show(Toast(message: "Couldn't delete history: \(error)", isError: true))
        }
    }
}

enum WindowID {
    static let main = "main"
    static let gallery = "design-gallery"
}

enum PauseText {
    static let title = "macOS paused Oriv Pulse"

    static func message(_ interval: DateInterval) -> String {
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated).hour().minute()
        return "Nothing was recorded from \(interval.start.formatted(format)) to \(interval.end.formatted(format)) "
            + "(\(PulseFormat.duration(interval.duration))). macOS usually does this to apps when the Mac runs out of memory."
    }

    static let advice = "Other apps may still be paused: press ⌥⌘Esc to see and resume them."
}
