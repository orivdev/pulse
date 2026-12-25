import Foundation

/// User-configurable alert rules.
public struct AlertRules: Sendable, Codable, Equatable {
    public var isEnabled = true
    /// Percent of one CPU core, like Activity Monitor (100 = one full core).
    public var cpuThreshold: Double = 90
    /// How long an app must stay above the threshold.
    public var cpuDuration: TimeInterval = 5 * 60
    public var memoryPressureAlerts = true
    /// How long memory pressure must stay elevated before alerting.
    public var pressureDuration: TimeInterval = 60
    /// Minimum time between two alerts about the same thing.
    public var cooldown: TimeInterval = 30 * 60
    public var quietHoursEnabled = false
    /// Minutes after midnight.
    public var quietStart = 22 * 60
    public var quietEnd = 7 * 60
    public var mutedAppKeys: Set<String> = []

    public init() {}

    public func isQuiet(at date: Date, calendar: Calendar = .current) -> Bool {
        guard quietHoursEnabled, quietStart != quietEnd else { return false }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        if quietStart < quietEnd { return minute >= quietStart && minute < quietEnd }
        return minute >= quietStart || minute < quietEnd // window crosses midnight
    }
}

/// Something currently worth the user's attention (shown in Overview whether or not it alerted).
public struct AttentionItem: Identifiable, Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        case sustainedCPU(appKey: String)
        case memoryPressure(MemoryPressure)
        /// Shown in Pulse only; it never sends a notification.
        case lowStorage(isCritical: Bool)
    }

    public var id: String {
        switch kind {
        case let .sustainedCPU(key): "cpu:" + key
        case .memoryPressure: "pressure"
        case .lowStorage: "storage"
        }
    }

    public var isCritical: Bool {
        switch kind {
        case .sustainedCPU: false
        case let .memoryPressure(pressure): pressure == .critical
        case let .lowStorage(isCritical): isCritical
        }
    }

    public let kind: Kind
    public let title: String
    public let detail: String
    public let since: Date
}

/// An alert that should be delivered as a notification.
public struct PulseAlert: Identifiable, Sendable, Hashable {
    public let id = UUID()
    public let item: AttentionItem
    public let date: Date
    /// App group to offer Quit / Mute for, if any.
    public let appKey: String?
}

/// Tracks sustained conditions across samples and decides when to alert.
public struct AlertEvaluator: Sendable {
    private var cpuSince: [String: Date] = [:]
    private var pressureSince: Date?
    private var storageSince: Date?
    private var lastFired: [String: Date] = [:]
    /// Critical items first.
    public private(set) var attention: [AttentionItem] = []

    public init() {}

    public mutating func evaluate(apps: [AppSample], pressure: MemoryPressure, disk: DiskStats? = nil, at date: Date,
                                  rules: AlertRules, calendar: Calendar = .current) -> [PulseAlert] {
        var items: [AttentionItem] = []
        var hot: [String: Date] = [:]

        for app in apps where app.cpuPercent >= rules.cpuThreshold {
            let since = cpuSince[app.key] ?? date
            hot[app.key] = since
            if date.timeIntervalSince(since) >= rules.cpuDuration {
                let minutes = max(Int(date.timeIntervalSince(since) / 60), 1)
                items.append(AttentionItem(
                    kind: .sustainedCPU(appKey: app.key),
                    title: "\(app.name) is using a lot of CPU",
                    detail: Self.cpuDetail(app.cpuPercent, minutes: minutes),
                    since: since))
            }
        }
        cpuSince = hot

        if pressure >= .warning {
            let since = pressureSince ?? date
            pressureSince = since
            if date.timeIntervalSince(since) >= rules.pressureDuration {
                let top = apps.filter(\.isControllable).max { $0.memoryBytes < $1.memoryBytes }
                items.append(AttentionItem(
                    kind: .memoryPressure(pressure),
                    title: pressure == .critical ? "Memory pressure is critical" : "Memory pressure is elevated",
                    detail: top.map { "Quitting \($0.name) would free the most: up to \(PulseFormat.bytes($0.memoryBytes))." }
                        ?? "macOS is running low on memory.",
                    since: since))
            }
        } else {
            pressureSince = nil
        }

        if let disk, disk.freeFraction < DiskStats.lowFreeFraction {
            let since = storageSince ?? date
            storageSince = since
            let isCritical = disk.freeFraction < DiskStats.criticalFreeFraction
            items.append(AttentionItem(
                kind: .lowStorage(isCritical: isCritical),
                title: isCritical ? "Storage is almost full" : "Storage is low",
                detail: "\(PulseFormat.space(disk.free)) free of \(PulseFormat.space(disk.total)). Caches and developer files are the easiest to clear.",
                since: since))
        } else {
            storageSince = nil
        }

        items = items.filter(\.isCritical) + items.filter { !$0.isCritical }
        attention = items
        guard rules.isEnabled, !rules.isQuiet(at: date, calendar: calendar) else { return [] }

        var alerts: [PulseAlert] = []
        for item in items {
            let appKey: String?
            switch item.kind {
            case let .sustainedCPU(key):
                appKey = key
                if rules.mutedAppKeys.contains(key) { continue }
            case .memoryPressure:
                appKey = nil
                if !rules.memoryPressureAlerts { continue }
            case .lowStorage:
                continue
            }
            if let last = lastFired[item.id], date.timeIntervalSince(last) < rules.cooldown { continue }
            lastFired[item.id] = date
            alerts.append(PulseAlert(item: item, date: date, appKey: appKey))
        }
        return alerts
    }

    /// "95% for 6 min." or, when an app keeps several cores busy, "248% for 8 min, like 2.5 of this Mac's 10 cores."
    static func cpuDetail(_ percent: Double, minutes: Int, cores: Int = ProcessInfo.processInfo.activeProcessorCount) -> String {
        let use = "\(PulseFormat.percent(percent)) for \(minutes) min"
        guard percent >= 150 else { return use + "." }
        return use + ", like \((percent / 100).formatted(.number.precision(.fractionLength(0...1)))) of this Mac's \(cores) cores."
    }
}
