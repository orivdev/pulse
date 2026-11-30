import Foundation
import IOKit
import IOKit.pwr_mgt

/// Battery condition, read from the battery's own gauge. MacBooks only.
public struct BatteryHealth: Hashable, Sendable {
    /// Full-charge capacity as a fraction of the design capacity ("Maximum Capacity" in System Settings).
    public var maximumCapacity: Double?
    public var cycleCount: Int?
    public var temperatureCelsius: Double?
    /// The connected power adapter, e.g. "67W USB-C Power Adapter".
    public var adapterName: String?
    public var adapterWatts: Int?

    public init(maximumCapacity: Double? = nil, cycleCount: Int? = nil, temperatureCelsius: Double? = nil,
                adapterName: String? = nil, adapterWatts: Int? = nil) {
        self.maximumCapacity = maximumCapacity
        self.cycleCount = cycleCount
        self.temperatureCelsius = temperatureCelsius
        self.adapterName = adapterName
        self.adapterWatts = adapterWatts
    }
}

/// Whole-Mac power, measured by the battery's power meter (MacBooks).
///
/// The meter reports a running total of power readings and how many readings it has taken. It
/// refreshes about once a minute, so the change in both between refreshes is the true average power
/// over that minute, which is steadier and more accurate than the instantaneous figure beside it.
public struct PowerMeter: Sendable {
    private var lastTotal: UInt64?
    private var lastCount: UInt64?
    private var lastWatts: Double?
    /// Set once the Mac is known to have no battery, so desktops don't look it up every time.
    private var isUnavailable = false

    public init() {}

    /// Average power in watts over the meter's latest period, or nil when this Mac has no power meter.
    public mutating func read() -> Double? {
        guard !isUnavailable else { return nil }
        guard let telemetry = BatteryRegistry.telemetry() else {
            if !BatteryRegistry.exists { isUnavailable = true }
            return lastWatts
        }
        let watts = Self.watts(total: telemetry.total, count: telemetry.count, instant: telemetry.instantMilliwatts,
                               lastTotal: lastTotal, lastCount: lastCount, lastWatts: lastWatts)
        lastTotal = telemetry.total
        lastCount = telemetry.count
        lastWatts = watts
        return watts
    }

    /// The average since the previous reading when the meter has moved on, otherwise the previous
    /// average (the meter hasn't refreshed yet), otherwise the instantaneous reading.
    static func watts(total: UInt64?, count: UInt64?, instant: Double?, lastTotal: UInt64?, lastCount: UInt64?,
                      lastWatts: Double?) -> Double? {
        if let total, let count, let lastTotal, let lastCount, count > lastCount, total >= lastTotal {
            let average = Double(total - lastTotal) / Double(count - lastCount) / 1000
            if average.isFinite, (0...1000).contains(average) { return average }
        }
        if let lastWatts, count == lastCount { return lastWatts }
        guard let instant, (0...1_000_000).contains(instant) else { return lastWatts }
        return instant / 1000
    }
}

enum BatteryRegistry {
    struct Telemetry {
        var instantMilliwatts: Double?
        /// Running total of the meter's milliwatt readings, and how many readings it has taken.
        var total: UInt64?
        var count: UInt64?
    }

    static var exists: Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        defer { if service != 0 { IOObjectRelease(service) } }
        return service != 0
    }

    private static func withBattery<T>(_ body: (io_registry_entry_t) -> T?) -> T? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        return body(service)
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func unsigned(_ value: Any?) -> UInt64? {
        guard let number = value as? NSNumber else { return nil }
        let signed = number.int64Value
        return signed >= 0 ? UInt64(signed) : nil
    }

    static func telemetry() -> Telemetry? {
        withBattery { entry in
            guard let data = property(entry, "PowerTelemetryData") as? [String: Any] else { return nil }
            return Telemetry(instantMilliwatts: (data["SystemLoad"] as? NSNumber)?.doubleValue,
                             total: unsigned(data["AccumulatedSystemLoad"]),
                             count: unsigned(data["SystemLoadAccumulatorCount"]))
        }
    }

    static func health() -> BatteryHealth? {
        withBattery { entry in
            var health = BatteryHealth()
            let design = (property(entry, "DesignCapacity") as? NSNumber)?.doubleValue ?? 0
            if let full = (property(entry, "NominalChargeCapacity") as? NSNumber)?.doubleValue, design > 0 {
                health.maximumCapacity = min(full / design, 1)
            }
            health.cycleCount = (property(entry, "CycleCount") as? NSNumber)?.intValue
            if let temperature = (property(entry, "Temperature") as? NSNumber)?.doubleValue, temperature > 0 {
                health.temperatureCelsius = temperature / 100
            }
            if let adapter = property(entry, "AdapterDetails") as? [String: Any],
               let watts = (adapter["Watts"] as? NSNumber)?.intValue, watts > 0 {
                health.adapterWatts = watts
                health.adapterName = adapter["Name"] as? String
            }
            return health
        }
    }
}

/// Something that is stopping the Mac or its display from sleeping.
public struct SleepAssertion: Hashable, Sendable, Identifiable {
    public var id: String { "\(pid)-\(type)-\(name)" }
    /// The process the assertion is for: the one that asked, or the one `caffeinate` is acting for.
    public let pid: Int32
    /// The process holding the assertion, when it acts for another (e.g. "caffeinate").
    public let viaProcess: String?
    public let processName: String
    public let type: String
    /// The reason the app gave, e.g. "Playing audio".
    public let name: String
    public let since: Date?

    public var preventsDisplaySleep: Bool {
        type == "PreventUserIdleDisplaySleep" || type == "NoDisplaySleepAssertion"
    }

    public init(pid: Int32, viaProcess: String?, processName: String, type: String, name: String, since: Date?) {
        self.pid = pid
        self.viaProcess = viaProcess
        self.processName = processName
        self.type = type
        self.name = name
        self.since = since
    }
}

public enum SleepAssertions {
    /// Assertion types that keep the Mac or its display awake.
    static let preventingTypes: Set<String> = [
        "PreventUserIdleSystemSleep", "PreventUserIdleDisplaySleep", "PreventSystemSleep",
        "NoIdleSleepAssertion", "NoDisplaySleepAssertion",
    ]

    /// What is keeping this Mac awake right now. Skips powerd's own bookkeeping, which only mirrors
    /// other assertions (such as "prevent sleep while display is on").
    public static func current() -> [SleepAssertion] {
        var unmanaged: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&unmanaged) == kIOReturnSuccess,
              let byProcess = unmanaged?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        var result: [SleepAssertion] = []
        for (pid, assertions) in byProcess {
            for assertion in assertions {
                guard let type = assertion["AssertType"] as? String, preventingTypes.contains(type) else { continue }
                let processName = assertion["Process Name"] as? String ?? ""
                guard processName != "powerd" else { continue }
                let onBehalf = (assertion["AssertionOnBehalfOfPID"] as? NSNumber)?.int32Value
                result.append(SleepAssertion(
                    pid: onBehalf.flatMap { $0 > 0 ? $0 : nil } ?? pid.int32Value,
                    viaProcess: onBehalf != nil ? processName : nil,
                    processName: processName, type: type,
                    name: assertion["AssertName"] as? String ?? "",
                    since: assertion["AssertStartWhen"] as? Date))
            }
        }
        return result.sorted { ($0.since ?? .distantFuture) < ($1.since ?? .distantFuture) }
    }
}
