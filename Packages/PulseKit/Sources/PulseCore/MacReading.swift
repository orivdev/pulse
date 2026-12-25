import Foundation

/// A one-off whole-Mac reading, for the widget and Shortcuts. It works inside the App Sandbox because it
/// never looks at other processes.
public struct MacReading: Sendable, Hashable {
    public var date: Date
    public var cpuPercent: Double
    public var memory: MemoryStats
    public var disk: DiskStats?
    public var battery: BatteryStats?

    public init(date: Date, cpuPercent: Double, memory: MemoryStats, disk: DiskStats?, battery: BatteryStats?) {
        self.date = date
        self.cpuPercent = cpuPercent
        self.memory = memory
        self.disk = disk
        self.battery = battery
    }

    /// Measures CPU over `window`; everything else is read once.
    public static func current(window: Duration = .seconds(1)) async -> MacReading {
        var sampler = SystemSampler()
        _ = sampler.sample()
        try? await Task.sleep(for: window)
        let stats = sampler.sample().stats
        return MacReading(date: Date(), cpuPercent: stats.cpu.total, memory: stats.memory,
                          disk: SystemProbe.disk(), battery: SystemProbe.battery())
    }

    /// Typical values for widget previews.
    public static let placeholder: MacReading = {
        var memory = MemoryStats()
        memory.total = 17_179_869_184
        memory.used = 10_737_418_240
        return MacReading(date: Date(timeIntervalSince1970: 1_800_000_000), cpuPercent: 14, memory: memory,
                          disk: DiskStats(free: 180_000_000_000, total: 494_000_000_000),
                          battery: BatteryStats(level: 0.82, isCharging: false, isOnACPower: false, minutesRemaining: nil))
    }()
}
