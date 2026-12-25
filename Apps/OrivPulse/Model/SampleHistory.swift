#if DEBUG
import Foundation
import PulseCore
import PulseStore

/// `--sample-history` (Debug builds): 30 days of made-up history in a temporary file, so screenshots never
/// show anyone's real apps and long ranges can be checked without waiting a month.
enum SampleHistory {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("--sample-history") }

    static func temporaryStoreURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "pulse-sample-\(ProcessInfo.processInfo.processIdentifier).sqlite")
    }

    static func removeTemporaryStore() {
        guard isRequested else { return }
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: temporaryStoreURL().path + suffix)
        }
    }

    private static let apps: [(key: String, name: String, path: String, cpu: Double, gigabytes: Double, watts: Double)] = [
        ("com.apple.dt.Xcode", "Xcode", "/Applications/Xcode.app", 60, 3.2, 2.1),
        ("com.apple.Safari", "Safari", "/Applications/Safari.app", 18, 1.9, 0.8),
        ("com.apple.mail", "Mail", "/System/Applications/Mail.app", 2, 0.5, 0.1),
        ("com.apple.Music", "Music", "/System/Applications/Music.app", 4, 0.4, 0.2),
        ("com.apple.Terminal", "Terminal", "/System/Applications/Utilities/Terminal.app", 6, 0.2, 0.2),
    ]

    /// Working hours are busy, nights are asleep, and one evening Pulse was paused.
    static func fill(_ store: PulseStore, now: Date = Date()) async throws {
        let calendar = Calendar.current
        let start = Int64(now.timeIntervalSince1970) / 3600 * 3600 - 30 * 86_400
        for hour in stride(from: start, through: Int64(now.timeIntervalSince1970), by: 3600) {
            let date = Date(timeIntervalSince1970: TimeInterval(hour))
            let clock = calendar.component(.hour, from: date)
            guard clock >= 7 || clock == 0 else { continue }
            let weekend = calendar.isDateInWeekend(date)
            let busy = weekend ? 0.35 : (10...18).contains(clock) ? 1.0 : 0.5
            var aggregator = MinuteAggregator()
            var records: [MinuteRecord] = []
            for minute in 0..<60 {
                let time = date.addingTimeInterval(TimeInterval(minute * 60))
                guard time <= now else { break }
                let phase = time.timeIntervalSince1970 / 600
                let load = busy * (0.7 + 0.3 * sin(phase) + 0.25 * sin(phase * 0.37))
                // A steady 55 seconds and a 5-second peak.
                for (offset, seconds, factor) in [(0.0, 55.0, 1.0), (55, 5, 1.7)] {
                    let sample = snapshot(at: time.addingTimeInterval(offset), interval: seconds, load: load * factor)
                    if let record = aggregator.add(sample) { records.append(record) }
                }
            }
            if let record = aggregator.flush() { records.append(record) }
            try await store.record(records, now: date)
        }
        try await store.prune(now: now)
        let pause = DateInterval(start: now.addingTimeInterval(-3 * 86_400), duration: 7 * 3600)
        try await store.addEvent(kind: "paused", appKey: nil, title: PauseText.title, message: PauseText.message(pause), at: pause.end)
    }

    private static func snapshot(at date: Date, interval: TimeInterval, load: Double) -> Snapshot {
        var system = SystemStats()
        system.cpu.total = min(100, 9 + 26 * load)
        system.memory.total = 17_179_869_184
        system.memory.used = UInt64(Double(system.memory.total) * min(0.9, 0.5 + 0.18 * load))
        system.power = 6 + 12 * load
        let samples = apps.map { app in
            AppSample(key: app.key, name: app.name, bundleID: app.key, bundlePath: app.path, kind: .app, processKeys: [],
                      threadCount: 20, cpuPercent: app.cpu * load, cpuTime: 0,
                      memoryBytes: UInt64(app.gigabytes * 1e9 * (0.8 + 0.2 * load)), diskReadRate: 0, diskWriteRate: 0,
                      energyRate: app.watts * load, launchDate: date, isAccessible: true, restriction: .none)
        }
        return Snapshot(date: date, interval: interval, isBaseline: false, system: system, processes: [], apps: samples)
    }
}
#endif
