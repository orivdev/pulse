import Foundation

/// Whole-Mac CPU, memory, network and thermal readings. It doesn't touch any process, so a
/// reading costs about 0.1 ms, which is cheap enough for the menu bar to update every few
/// seconds while the full process scan runs less often.
public struct SystemSampler: Sendable {
    private var previousUptime: UInt64?
    private var previousTicks: [CoreTicks] = []
    private var previousNetwork: (received: UInt64, sent: UInt64)?
    /// Gaps longer than this (sleep, a stalled loop) produce a baseline reading.
    private let maximumGap: TimeInterval

    public init(maximumGap: TimeInterval = 60) {
        self.maximumGap = maximumGap
    }

    public mutating func reset() {
        previousUptime = nil
        previousTicks = []
        previousNetwork = nil
    }

    /// Rates (CPU, network) are averages since the previous call. `isBaseline` is true when there
    /// was no usable previous reading, in which case the rates are zero.
    public mutating func sample() -> (stats: SystemStats, interval: TimeInterval, isBaseline: Bool) {
        let uptime = DispatchTime.now().uptimeNanoseconds
        var elapsed: TimeInterval = 0
        if let previousUptime, uptime > previousUptime {
            elapsed = TimeInterval(uptime - previousUptime) / 1e9
        }
        let isBaseline = elapsed <= 0.05 || elapsed > maximumGap
        previousUptime = uptime

        var stats = SystemStats()
        let ticks = SystemProbe.cpuTicks()
        let layout = SystemProbe.coreLayout
        stats.cpu = SystemProbe.cpuStats(previous: isBaseline ? [] : previousTicks, current: ticks,
                                         efficiency: layout.efficiency, performance: layout.performance)
        previousTicks = ticks
        stats.memory = SystemProbe.memory()
        let network = SystemProbe.networkBytes()
        if !isBaseline, let old = previousNetwork {
            stats.networkInRate = network.received >= old.received ? Double(network.received - old.received) / elapsed : 0
            stats.networkOutRate = network.sent >= old.sent ? Double(network.sent - old.sent) / elapsed : 0
        }
        previousNetwork = network
        stats.thermal = SystemProbe.thermal()
        stats.uptime = ProcessInfo.processInfo.systemUptime
        return (stats, isBaseline ? 0 : elapsed, isBaseline)
    }
}
