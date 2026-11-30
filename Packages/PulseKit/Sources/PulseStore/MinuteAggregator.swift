import Foundation
import PulseCore

/// One app's usage summarised over one minute.
public struct AppMinute: Sendable, Equatable {
    public var appKey: String
    public var name: String
    public var bundleID: String?
    public var bundlePath: String?
    public var kind: ProcessKind
    public var cpuAverage: Double
    public var cpuMax: Double
    /// CPU time consumed during the minute, in seconds.
    public var cpuSeconds: Double
    public var memoryAverage: Double
    public var memoryMax: Double
    public var diskRead: Double
    public var diskWrite: Double
    public var energy: Double
    public var processes: Int
    public var samples: Int
}

public struct SystemMinute: Sendable, Equatable {
    public var cpuAverage: Double
    public var cpuMax: Double
    public var memoryUsedAverage: Double
    public var memoryUsedMax: Double
    public var memoryTotal: Double
    public var pressureMax: MemoryPressure
    public var swapUsed: Double
    public var networkIn: Double
    public var networkOut: Double
    public var samples: Int
    /// Whole-Mac power in watts from the battery's power meter; nil on Macs without one.
    public var powerAverage: Double? = nil
    public var powerMax: Double? = nil
    /// Sum of every app's estimated power, in watts.
    public var appPower: Double = 0
    public var batteryLevel: Double? = nil
    public var onBattery: Bool? = nil
}

public struct MinuteRecord: Sendable {
    /// Unix seconds at the start of the minute.
    public let minute: Int64
    public let apps: [AppMinute]
    public let system: SystemMinute
}

/// Folds frequent snapshots into per-minute rows, so history stays small.
///
/// Averages are weighted by each snapshot's interval, so a minute that mixes 5-second samples
/// (a window is open) with 15-second ones (only the menu bar is showing) is still averaged over time.
public struct MinuteAggregator: Sendable {
    /// Apps below both thresholds for a whole minute are not stored.
    public var minimumCPU: Double = 0.1
    public var minimumMemory: Double = 20 * 1024 * 1024

    private var minute: Int64?
    private var apps: [String: AppMinute] = [:]
    private var system: SystemMinute?
    /// Seconds covered by the samples folded into each app's row, and into the system row.
    private var appSeconds: [String: Double] = [:]
    private var systemSeconds = 0.0
    private var powerSeconds = 0.0

    public init() {}

    /// Adds a snapshot. Returns the previous minute once a snapshot from a later minute arrives.
    public mutating func add(_ snapshot: Snapshot) -> MinuteRecord? {
        guard !snapshot.isBaseline else { return nil }
        let bucket = Int64(snapshot.date.timeIntervalSince1970) / 60 * 60
        var completed: MinuteRecord?
        if let minute, minute != bucket {
            completed = flush()
        }
        minute = bucket
        let weight = max(snapshot.interval, 0.001)

        for app in snapshot.apps {
            let memory = Double(app.memoryBytes)
            var row = apps[app.key] ?? AppMinute(
                appKey: app.key, name: app.name, bundleID: app.bundleID, bundlePath: app.bundlePath, kind: app.kind,
                cpuAverage: 0, cpuMax: 0, cpuSeconds: 0, memoryAverage: 0, memoryMax: 0,
                diskRead: 0, diskWrite: 0, energy: 0, processes: 0, samples: 0)
            // Time-weighted running sums are stored in the "average" fields and divided on flush.
            row.cpuAverage += app.cpuPercent * weight
            row.cpuMax = max(row.cpuMax, app.cpuPercent)
            row.cpuSeconds += app.cpuPercent / 100 * snapshot.interval
            row.memoryAverage += memory * weight
            row.memoryMax = max(row.memoryMax, memory)
            row.diskRead += app.diskReadRate * weight
            row.diskWrite += app.diskWriteRate * weight
            row.energy += app.energyRate * weight
            row.processes = max(row.processes, app.processCount)
            row.samples += 1
            row.kind = app.kind
            apps[app.key] = row
            appSeconds[app.key, default: 0] += weight
        }

        let stats = snapshot.system
        var sys = system ?? SystemMinute(cpuAverage: 0, cpuMax: 0, memoryUsedAverage: 0, memoryUsedMax: 0,
                                         memoryTotal: 0, pressureMax: .normal, swapUsed: 0,
                                         networkIn: 0, networkOut: 0, samples: 0)
        sys.cpuAverage += stats.cpu.total * weight
        sys.cpuMax = max(sys.cpuMax, stats.cpu.total)
        sys.memoryUsedAverage += Double(stats.memory.used) * weight
        sys.memoryUsedMax = max(sys.memoryUsedMax, Double(stats.memory.used))
        sys.memoryTotal = Double(stats.memory.total)
        sys.pressureMax = max(sys.pressureMax, stats.memory.pressure)
        sys.swapUsed = Double(stats.memory.swapUsed)
        sys.networkIn += stats.networkInRate * weight
        sys.networkOut += stats.networkOutRate * weight
        sys.appPower += snapshot.apps.reduce(0) { $0 + $1.energyRate } * weight
        if let power = stats.power {
            sys.powerAverage = (sys.powerAverage ?? 0) + power * weight
            sys.powerMax = max(sys.powerMax ?? 0, power)
            powerSeconds += weight
        }
        if let battery = stats.battery {
            sys.batteryLevel = battery.level
            sys.onBattery = !battery.isOnACPower
        }
        sys.samples += 1
        system = sys
        systemSeconds += weight
        return completed
    }

    /// Emits the minute in progress (for example when the app quits).
    public mutating func flush() -> MinuteRecord? {
        let appSeconds = appSeconds
        let systemSeconds = systemSeconds
        let powerSeconds = powerSeconds
        defer {
            apps = [:]
            system = nil
            minute = nil
            self.appSeconds = [:]
            self.systemSeconds = 0
            self.powerSeconds = 0
        }
        guard let minute, let system, system.samples > 0 else { return nil }
        let rows = apps.values.compactMap { row -> AppMinute? in
            var row = row
            let count = max(appSeconds[row.appKey] ?? 0, 0.001)
            row.cpuAverage /= count
            row.memoryAverage /= count
            row.diskRead /= count
            row.diskWrite /= count
            row.energy /= count
            guard row.cpuMax >= minimumCPU || row.memoryMax >= minimumMemory else { return nil }
            return row
        }
        var sys = system
        let count = max(systemSeconds, 0.001)
        sys.cpuAverage /= count
        sys.memoryUsedAverage /= count
        sys.networkIn /= count
        sys.networkOut /= count
        sys.appPower /= count
        if let power = sys.powerAverage { sys.powerAverage = power / max(powerSeconds, 0.001) }
        return MinuteRecord(minute: minute, apps: rows, system: sys)
    }
}
