import Foundation
import Testing
@testable import PulseCore
@testable import PulseStore

private func makeApp(_ key: String, name: String? = nil, cpu: Double, memory: UInt64, energy: Double = 0) -> AppSample {
    AppSample(key: key, name: name ?? key.capitalized, bundleID: "dev.test.\(key)", bundlePath: "/Applications/\(key).app",
              kind: .app, processKeys: [ProcessKey(pid: 1, startTime: 1)], threadCount: 4, cpuPercent: cpu,
              cpuTime: 0, memoryBytes: memory, diskReadRate: 0, diskWriteRate: 0, energyRate: energy,
              launchDate: .now, isAccessible: true, restriction: .none)
}

private func makeSnapshot(at date: Date, interval: TimeInterval = 5, apps: [AppSample], power: Double? = nil) -> Snapshot {
    var system = SystemStats()
    system.power = power
    system.cpu.total = apps.reduce(0) { $0 + $1.cpuPercent } / 10
    system.memory.total = 16_000_000_000
    system.memory.used = 8_000_000_000
    return Snapshot(date: date, interval: interval, isBaseline: false, system: system, processes: [], apps: apps)
}

@Suite struct MinuteAggregatorTests {
    @Test func emitsAveragedMinuteWhenTheMinuteChanges() throws {
        var aggregator = MinuteAggregator()
        let minute = Date(timeIntervalSince1970: 1_800_000_000) // on a minute boundary
        #expect(aggregator.add(makeSnapshot(at: minute, apps: [makeApp("a", cpu: 100, memory: 100_000_000)])) == nil)
        #expect(aggregator.add(makeSnapshot(at: minute + 30, apps: [makeApp("a", cpu: 50, memory: 300_000_000)])) == nil)
        let emitted = aggregator.add(makeSnapshot(at: minute + 61, apps: [makeApp("a", cpu: 0, memory: 0)]))
        let record = try #require(emitted)
        #expect(record.minute == 1_800_000_000)
        let row = try #require(record.apps.first)
        #expect(row.cpuAverage == 75)
        #expect(row.cpuMax == 100)
        #expect(row.cpuSeconds == 7.5) // (1.0 + 0.5) cores × 5 s
        #expect(row.memoryAverage == 200_000_000)
        #expect(row.samples == 2)
    }

    @Test func dropsIdleTinyApps() throws {
        var aggregator = MinuteAggregator()
        let minute = Date(timeIntervalSince1970: 1_800_000_000)
        _ = aggregator.add(makeSnapshot(at: minute, apps: [makeApp("idle", cpu: 0, memory: 1_000), makeApp("busy", cpu: 5, memory: 1_000)]))
        let flushed = aggregator.flush()
        let record = try #require(flushed)
        #expect(record.apps.map(\.appKey) == ["busy"])
    }

    @Test func weightsAveragesByInterval() throws {
        // 15 s at 100% (menu bar only), then three 5 s samples at 0% (window open): 50% over 30 s.
        var aggregator = MinuteAggregator()
        let minute = Date(timeIntervalSince1970: 1_800_000_000)
        _ = aggregator.add(makeSnapshot(at: minute + 15, interval: 15, apps: [makeApp("a", cpu: 100, memory: 400)]))
        for offset in [20.0, 25, 30] {
            _ = aggregator.add(makeSnapshot(at: minute + offset, interval: 5, apps: [makeApp("a", cpu: 0, memory: 100)]))
        }
        let flushed = aggregator.flush()
        let record = try #require(flushed)
        let row = try #require(record.apps.first)
        #expect(abs(row.cpuAverage - 50) < 0.0001)
        #expect(abs(row.memoryAverage - 250) < 0.0001)
        #expect(abs(row.cpuSeconds - 15) < 0.0001)
        #expect(row.samples == 4)
        #expect(abs(record.system.cpuAverage - 5) < 0.0001) // the helper sets system CPU to apps' total / 10
    }

    @Test func ignoresBaselineSnapshots() {
        var aggregator = MinuteAggregator()
        let baseline = Snapshot(date: .now, interval: 0, isBaseline: true, system: SystemStats(), processes: [], apps: [])
        #expect(aggregator.add(baseline) == nil)
        #expect(aggregator.flush() == nil)
    }
}

@Suite struct PulseStoreTests {
    private func temporaryStore() throws -> PulseStore {
        let url = FileManager.default.temporaryDirectory.appending(path: "pulse-test-\(UUID().uuidString).sqlite")
        return try PulseStore(url: url)
    }

    @Test func recordsAndQueriesMinutes() async throws {
        let store = try temporaryStore()
        var aggregator = MinuteAggregator()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for minute in 0..<5 {
            let date = start + TimeInterval(minute * 60)
            let apps = [makeApp("safari", cpu: Double(10 * (minute + 1)), memory: 500_000_000),
                        makeApp("mail", cpu: 1, memory: 200_000_000)]
            if let record = aggregator.add(makeSnapshot(at: date, interval: 60, apps: apps)) {
                try await store.record(record, now: date)
            }
        }
        if let record = aggregator.flush() { try await store.record(record, now: start + 300) }

        let range = DateInterval(start: start, end: start + 3600)
        let top = try await store.topApps(range)
        #expect(top.first?.appKey == "safari")
        #expect(top.first?.activeMinutes == 5)
        #expect(top.first?.name == "Safari")
        #expect(abs((top.first?.cpuSeconds ?? 0) - 90) < 0.001) // (0.1+…+0.5) × 60 s

        let series = try await store.appSeries(appKey: "safari", range)
        #expect(series.map(\.cpuAverage) == [10, 20, 30, 40, 50])

        let spike = try await store.appsAt(start + 4 * 60 + 10)
        #expect(spike.first?.appKey == "safari")

        let system = try await store.systemSeries(range)
        #expect(system.count == 5)

        let csv = try await store.exportCSV(range)
        #expect(csv.split(separator: "\n").count == 11) // header + 10 rows
    }

    @Test func rollsUpCompletedHoursForLongRanges() async throws {
        let store = try temporaryStore()
        let start = Date(timeIntervalSince1970: 1_800_000_000 / 3600 * 3600)
        var aggregator = MinuteAggregator()
        // Two hours of one sample per minute, then one minute in the third hour.
        for minute in 0...121 {
            let date = start + TimeInterval(minute * 60)
            if let record = aggregator.add(makeSnapshot(at: date, interval: 60, apps: [makeApp("xcode", cpu: 100, memory: 1_000_000_000)])) {
                try await store.record(record, now: date)
            }
        }
        let week = DateInterval(start: start - 86_400 * 3, end: start + 86_400 * 4)
        let top = try await store.topApps(week)
        #expect(top.first?.appKey == "xcode")
        #expect(top.first?.activeMinutes == 120)
        #expect(abs((top.first?.cpuSeconds ?? 0) - 7200) < 0.01)
        #expect(try await store.systemSeries(week).count == 2)
    }

    @Test func writesBatchesInOneCallAndKeepsAppNamesCurrent() async throws {
        let store = try temporaryStore()
        var aggregator = MinuteAggregator()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var records: [MinuteRecord] = []
        for minute in 0..<6 {
            let app = makeApp("notes", name: minute == 5 ? "Notes Renamed" : nil, cpu: 10, memory: 100_000_000)
            if let record = aggregator.add(makeSnapshot(at: start + TimeInterval(minute * 60), interval: 60, apps: [app])) {
                records.append(record)
            }
        }
        if let record = aggregator.flush() { records.append(record) }
        #expect(records.count == 6)
        try await store.record(records, now: start + 360)

        let range = DateInterval(start: start, end: start + 3600)
        #expect(try await store.appSeries(appKey: "notes", range).count == 6)
        #expect(try await store.systemSeries(range).count == 6)
        // App rows are only rewritten when something changes, but a change still lands.
        #expect(try await store.topApps(range).first?.name == "Notes Renamed")

        // After deleting everything, the next write recreates the app row.
        try await store.deleteAll()
        try await store.record(records[0], now: start + 400)
        #expect(try await store.topApps(range).first?.name == "Notes")
    }

    @Test func mergesPathKeyedHistoryIntoBundleIDs() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "pulse-merge-\(UUID().uuidString).sqlite")
        _ = try PulseStore(url: url)
        // Simulate an early build's rows: the same app under its bundle path and its bundle ID.
        let raw = try SQLiteConnection(path: url.path)
        try raw.execute("""
        DELETE FROM meta WHERE key = 'keys_by_bundle_id';
        INSERT INTO apps VALUES ('/Applications/Orb.app', 'Orb', 'dev.orb', '/Applications/Orb.app', 'app', 0);
        INSERT INTO apps VALUES ('dev.orb', 'Orb', 'dev.orb', '/Applications/Orb.app', 'app', 0);
        INSERT INTO app_minutes VALUES (1800000000, '/Applications/Orb.app', 10, 20, 6, 1e9, 1e9, 0, 0, 0, 1, 12);
        INSERT INTO app_minutes VALUES (1800000060, '/Applications/Orb.app', 10, 20, 6, 1e9, 1e9, 0, 0, 0, 1, 12);
        INSERT INTO app_minutes VALUES (1800000060, 'dev.orb', 30, 40, 18, 1e9, 1e9, 0, 0, 0, 1, 12);
        """)
        let store = try PulseStore(url: url)
        let range = DateInterval(start: Date(timeIntervalSince1970: 1_800_000_000 - 60), duration: 600)
        let top = try await store.topApps(range)
        #expect(top.map(\.appKey) == ["dev.orb"])
        #expect(top.first?.activeMinutes == 2) // the clashing minute keeps the bundle-ID row
        #expect(abs((top.first?.cpuSeconds ?? 0) - 24) < 0.001)
    }

    @Test func eventsAndDeleteAll() async throws {
        let store = try temporaryStore()
        try await store.addEvent(kind: "cpu", appKey: "a", title: "Hot", message: "A is hot")
        let all = DateInterval(start: .distantPast, end: .distantFuture)
        #expect(try await store.events(all).count == 1)
        try await store.deleteAll()
        #expect(try await store.events(all).isEmpty)
    }

    @Test func pruneRemovesExpiredMinutes() async throws {
        let store = try temporaryStore()
        var aggregator = MinuteAggregator()
        let old = Date(timeIntervalSince1970: 1_800_000_000)
        _ = aggregator.add(makeSnapshot(at: old, apps: [makeApp("a", cpu: 50, memory: 100_000_000)]))
        let flushed = aggregator.flush()
        try await store.record(try #require(flushed), now: old)
        try await store.prune(now: old + 2 * 86_400)
        #expect(try await store.appSeries(appKey: "a", DateInterval(start: old - 60, end: old + 60)).isEmpty)
    }

    /// Pulse stopped partway through an hour, then started again after its minutes expired.
    @Test func pruneSummarizesAnUnfinishedHourFirst() async throws {
        let (store, start) = try await twoHours()
        let week = DateInterval(start: start - 5 * 86_400, end: start + 2 * 86_400)
        let later = start + 3 * 86_400
        try await store.setRetention(days: 30, now: later)
        #expect(try await store.systemSeries(DateInterval(start: start, end: start + 7200)).isEmpty)
        #expect(try await store.systemSeries(week).map(\.minutes) == [30, 60, 1])
        #expect(try await store.appsAt(start + 7200 + 60).isEmpty)

        // Pruning again keeps the summaries as they are.
        try await store.prune(now: later + 7200)
        #expect(try await store.systemSeries(week).map(\.minutes) == [30, 60, 1])
    }

    @Test func recordsPowerAndEnergyUsed() async throws {
        let store = try temporaryStore()
        let start = Date(timeIntervalSince1970: 1_800_000_000 / 3600 * 3600)
        var aggregator = MinuteAggregator()
        // Two hours at 12 W for the Mac; Safari uses 3 W, Mail 1 W but more CPU.
        for minute in 0...121 {
            let date = start + TimeInterval(minute * 60)
            let apps = [makeApp("safari", cpu: 5, memory: 100_000_000, energy: 3),
                        makeApp("mail", cpu: 50, memory: 100_000_000, energy: 1)]
            if let record = aggregator.add(makeSnapshot(at: date, interval: 60, apps: apps, power: 12)) {
                try await store.record(record, now: date)
            }
        }
        let hour = DateInterval(start: start, end: start + 3599)
        let minutes = try await store.systemSeries(hour)
        #expect(minutes.count == 60)
        #expect(minutes.allSatisfy { $0.power == 12 && $0.powerMinutes == 1 && abs($0.appPower - 4) < 0.0001 })
        let byEnergy = try await store.topApps(hour, by: .energy)
        #expect(byEnergy.map(\.appKey) == ["safari", "mail"])
        #expect(abs((byEnergy.first?.energyWattHours ?? 0) - 3) < 0.0001) // 3 W for an hour
        #expect(try await store.topApps(hour).first?.appKey == "mail")

        let week = DateInterval(start: start - 86_400 * 3, end: start + 86_400 * 4)
        let hours = try await store.systemSeries(week)
        #expect(hours.count == 2)
        let wattHours = hours.reduce(0) { $0 + ($1.power ?? 0) * Double($1.powerMinutes) / 60 }
        #expect(abs(wattHours - 24) < 0.0001)
        let apps = try await store.topApps(week, by: .energy)
        #expect(abs((apps.first?.energyWattHours ?? 0) - 6) < 0.0001)
        #expect(abs((apps.first?.energyAverage ?? 0) - 3) < 0.0001)
    }

    @Test func leavesTablesEarlierBuildsWriteUnchanged() async throws {
        // Builds from before power was recorded insert into these tables by position.
        let store = try temporaryStore()
        let db = try SQLiteConnection(path: store.url.path)
        for table in ["system_minutes", "system_hours"] {
            let columns = try db.prepare("SELECT COUNT(*) FROM pragma_table_info('\(table)')").query { $0.int(0) }
            #expect(columns == [11])
        }
    }

    @Test func recordsLaunchesAndExportsJSON() async throws {
        let store = try temporaryStore()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        try await store.recordLaunch(appKey: "dev.test.safari", at: start)
        try await store.recordLaunch(appKey: "dev.test.safari", at: start + 600)
        try await store.recordLaunch(appKey: "dev.test.mail", at: start + 600)
        let range = DateInterval(start: start - 60, end: start + 3600)
        #expect(try await store.launches(appKey: "dev.test.safari", range).count == 2)

        var aggregator = MinuteAggregator()
        _ = aggregator.add(makeSnapshot(at: start + 30, apps: [makeApp("safari", cpu: 10, memory: 1_000)], power: 9))
        try await store.record(try #require(aggregator.flush()), now: start + 60)
        let data = try await store.exportJSON(range, now: start + 120)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export = try decoder.decode(HistoryExport.self, from: data)
        #expect(export.apps.map(\.app) == ["Safari"])
        #expect(export.system.first?.macPowerWatts == 9)
        #expect(export.resolution == "minute")
    }

    @Test func shorterRetentionRemovesOlderHistoryAtOnce() async throws {
        let store = try temporaryStore()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try await store.recordLaunch(appKey: "old", at: now - 10 * 86_400)
        try await store.recordLaunch(appKey: "new", at: now - 3600)
        try await store.setRetention(days: 7, now: now)
        let all = DateInterval(start: now - 40 * 86_400, end: now)
        #expect(try await store.launches(appKey: "old", all).isEmpty)
        #expect(try await store.launches(appKey: "new", all).count == 1)
    }

    /// Two full hours, the first with a 30-minute gap, plus the start of a third so both are rolled up.
    private func twoHours() async throws -> (PulseStore, Date) {
        let store = try temporaryStore()
        let start = Date(timeIntervalSince1970: 1_800_000_000 / 3600 * 3600)
        var aggregator = MinuteAggregator()
        for minute in 0...121 where !(30..<60).contains(minute) {
            let date = start + TimeInterval(minute * 60)
            let apps = minute < 60 ? [makeApp("render", cpu: 200, memory: 100_000_000), makeApp("mail", cpu: 10, memory: 100_000_000)]
                                   : [makeApp("mail", cpu: 10, memory: 100_000_000)]
            if let record = aggregator.add(makeSnapshot(at: date, interval: 60, apps: apps, power: 12)) {
                try await store.record(record, now: date)
            }
        }
        return (store, start)
    }

    @Test func weekViewKnowsHowManyMinutesWereRecorded() async throws {
        let (store, start) = try await twoHours()
        let week = DateInterval(start: start - 5 * 86_400, end: start + 2 * 86_400)
        let hours = try await store.systemSeries(week)
        #expect(hours.map(\.minutes) == [30, 60])
        let minutes = try await store.systemSeries(DateInterval(start: start, end: start + 7200))
        #expect(minutes.allSatisfy { $0.minutes == 1 })
        #expect(minutes.count == 91)
    }

    @Test func namesTheAppsBehindABusyHour() async throws {
        let (store, start) = try await twoHours()
        let first = try await store.appsAt(start + 1234, hourly: true)
        #expect(first.map(\.appKey) == ["render", "mail"])
        #expect(first.first?.activeMinutes == 30)
        #expect(abs((first.first?.cpuAverageWhileActive ?? 0) - 200) < 0.0001)
        #expect(try await store.appsAt(start + 3600, hourly: true).map(\.appKey) == ["mail"])
        #expect(try await store.appsAt(start + 61).first?.activeMinutes == 1)
    }

    @Test func exportsHoursForLongRanges() async throws {
        let (store, start) = try await twoHours()
        let week = DateInterval(start: start - 5 * 86_400, end: start + 2 * 86_400)
        let csv = try await store.exportCSV(week).split(separator: "\n")
        #expect(csv.count == 4) // header, render and mail in the first hour, mail in the second
        #expect(csv[0].hasSuffix(",minutes"))
        #expect(csv.dropFirst().map { $0.split(separator: ",").last } == ["30", "30", "60"])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export = try decoder.decode(HistoryExport.self, from: try await store.exportJSON(week))
        #expect(export.resolution == "hour")
        #expect(export.apps.map(\.minutes) == [30, 30, 60])
        #expect(export.system.map(\.minutes) == [30, 60])
    }
}
