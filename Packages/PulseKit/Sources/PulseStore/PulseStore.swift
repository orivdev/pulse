import Foundation
import PulseCore

public struct SystemPoint: Sendable, Identifiable, Hashable {
    public var id: Date { date }
    public let date: Date
    public let cpuAverage: Double
    public let cpuMax: Double
    public let memoryUsed: Double
    public let memoryTotal: Double
    public let pressure: MemoryPressure
    /// Whole-Mac power in watts (measured), nil when it wasn't recorded.
    public var power: Double? = nil
    public var powerMax: Double? = nil
    /// Minutes this point's power average covers (1 for a minute row, up to 60 for an hour).
    public var powerMinutes: Int = 0
    /// Estimated power of all apps, in watts.
    public var appPower: Double = 0
    public var batteryLevel: Double? = nil
    public var onBattery = false
    /// Minutes actually recorded in this point (1 for a minute row, up to 60 for an hour).
    public var minutes: Int = 1
}

public struct AppPoint: Sendable, Identifiable, Hashable {
    public var id: Date { date }
    public let date: Date
    public let cpuAverage: Double
    public let cpuMax: Double
    public let memoryAverage: Double
    public let memoryMax: Double
    /// Estimated power in watts.
    public var energy: Double = 0
}

public struct AppUsageSummary: Sendable, Identifiable, Hashable {
    public var id: String { appKey }
    public let appKey: String
    public let name: String
    public let bundleID: String?
    public let bundlePath: String?
    public let kind: ProcessKind
    public let cpuSeconds: Double
    public let cpuMax: Double
    public let memoryAverage: Double
    public let memoryMax: Double
    public let energyAverage: Double
    /// Minutes in which the app was recorded.
    public let activeMinutes: Int
    /// Estimated energy used over the period, in watt-hours.
    public var energyWattHours: Double = 0

    /// Average CPU while the app was running, as percent of one core.
    public var cpuAverageWhileActive: Double {
        activeMinutes == 0 ? 0 : cpuSeconds / Double(activeMinutes * 60) * 100
    }
}

/// How `topApps` ranks apps.
public enum AppRanking: Sendable {
    case cpuTime, energy
}

public struct StoredEvent: Sendable, Identifiable, Hashable {
    public let id: Int64
    public let date: Date
    public let kind: String
    public let appKey: String?
    public let title: String
    public let message: String
}

public struct RetentionPolicy: Sendable {
    public var minutes: TimeInterval = 26 * 3600
    public var hours: TimeInterval = 31 * 86_400
    public var events: TimeInterval = 31 * 86_400
    public init() {}
}

/// Local history database. Everything stays in the user's Library folder on this Mac.
///
/// Minute rows feed the views up to 24 hours; hourly roll-ups feed the 7- and 30-day views.
public actor PulseStore {
    public nonisolated let url: URL
    private let db: SQLiteConnection
    private var retention: RetentionPolicy
    private var lastPrune: Date = .distantPast
    /// App rows already written, so unchanged apps aren't rewritten every minute.
    private var writtenApps: [String: WrittenApp] = [:]

    private struct WrittenApp: Equatable {
        var name: String
        var bundleID: String?
        var bundlePath: String?
        var kind: ProcessKind
        /// `last_seen` is refreshed at most hourly.
        var hour: Int64
    }

    /// `~/Library/Application Support/<folder>/history.sqlite`. Release builds use "Oriv Pulse";
    /// Debug builds pass their own folder so they never read, lock or prune real history.
    public static func defaultURL(folder name: String = "Oriv Pulse") throws -> URL {
        precondition(!name.isEmpty && !name.contains("/"), "A folder name, not a path")
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
        let folder = support.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "history.sqlite")
    }

    public init(url: URL, retention: RetentionPolicy = RetentionPolicy()) throws {
        self.url = url
        self.retention = retention
        db = try SQLiteConnection(path: url.path)
        try db.execute("""
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
        CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT);
        CREATE TABLE IF NOT EXISTS apps (
            app_key TEXT PRIMARY KEY, name TEXT NOT NULL, bundle_id TEXT, bundle_path TEXT,
            kind TEXT NOT NULL, last_seen INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS app_minutes (
            ts INTEGER NOT NULL, app_key TEXT NOT NULL, cpu_avg REAL, cpu_max REAL, cpu_seconds REAL,
            mem_avg REAL, mem_max REAL, disk_read REAL, disk_write REAL, energy REAL,
            procs INTEGER, samples INTEGER, PRIMARY KEY (ts, app_key)) WITHOUT ROWID;
        CREATE INDEX IF NOT EXISTS app_minutes_by_app ON app_minutes (app_key, ts);
        CREATE TABLE IF NOT EXISTS app_hours (
            ts INTEGER NOT NULL, app_key TEXT NOT NULL, cpu_avg REAL, cpu_max REAL, cpu_seconds REAL,
            mem_avg REAL, mem_max REAL, disk_read REAL, disk_write REAL, energy REAL,
            procs INTEGER, samples INTEGER, minutes INTEGER, PRIMARY KEY (ts, app_key)) WITHOUT ROWID;
        CREATE INDEX IF NOT EXISTS app_hours_by_app ON app_hours (app_key, ts);
        CREATE TABLE IF NOT EXISTS system_minutes (
            ts INTEGER PRIMARY KEY, cpu_avg REAL, cpu_max REAL, mem_used_avg REAL, mem_used_max REAL,
            mem_total REAL, pressure_max INTEGER, swap_used REAL, net_in REAL, net_out REAL, samples INTEGER);
        CREATE TABLE IF NOT EXISTS system_hours (
            ts INTEGER PRIMARY KEY, cpu_avg REAL, cpu_max REAL, mem_used_avg REAL, mem_used_max REAL,
            mem_total REAL, pressure_max INTEGER, swap_used REAL, net_in REAL, net_out REAL, samples INTEGER);
        -- Power lives in its own tables, so builds from before it was recorded can still write history.
        CREATE TABLE IF NOT EXISTS power_minutes (
            ts INTEGER PRIMARY KEY, power_avg REAL, power_max REAL, app_power REAL, battery_level REAL,
            on_battery INTEGER);
        CREATE TABLE IF NOT EXISTS power_hours (
            ts INTEGER PRIMARY KEY, power_avg REAL, power_max REAL, app_power REAL, battery_level REAL,
            on_battery INTEGER, power_minutes INTEGER);
        CREATE TABLE IF NOT EXISTS events (
            id INTEGER PRIMARY KEY AUTOINCREMENT, ts INTEGER NOT NULL, kind TEXT NOT NULL,
            app_key TEXT, title TEXT NOT NULL, message TEXT NOT NULL);
        CREATE INDEX IF NOT EXISTS events_by_time ON events (ts);
        CREATE TABLE IF NOT EXISTS app_launches (ts INTEGER NOT NULL, app_key TEXT NOT NULL);
        CREATE INDEX IF NOT EXISTS app_launches_by_app ON app_launches (app_key, ts);
        """)
        try Self.mergeAppKeysIntoBundleIDs(db)
        try Self.clearMisreadEnergy(db)
    }

    /// Builds before December 2026 read a kernel energy counter that stays at zero for most work, so
    /// their per-app energy is far too low. Those figures are cleared once rather than mixed with correct ones.
    private static func clearMisreadEnergy(_ db: SQLiteConnection) throws {
        let done = try db.prepare("SELECT value FROM meta WHERE key = 'energy_counter'").query { $0.text(0) }.first ?? nil
        guard done == nil else { return }
        try db.transaction {
            try db.execute("UPDATE app_minutes SET energy = 0; UPDATE app_hours SET energy = 0;")
            try db.execute("INSERT OR REPLACE INTO meta (key, value) VALUES ('energy_counter', 'energy_nj')")
        }
    }

    /// Early builds keyed apps by bundle path; apps are now keyed by bundle ID so history survives
    /// moving or updating an app. Folds any path-keyed rows into their bundle ID once.
    private static func mergeAppKeysIntoBundleIDs(_ db: SQLiteConnection) throws {
        let done = try db.prepare("SELECT value FROM meta WHERE key = 'keys_by_bundle_id'").query { $0.text(0) }.first ?? nil
        guard done == nil else { return }
        try db.transaction {
            let stale = "SELECT app_key FROM apps WHERE bundle_id IS NOT NULL AND bundle_id != app_key"
            for table in ["app_minutes", "app_hours"] {
                // Where both keys have a row for the same time, keep the bundle-ID row.
                try db.execute("""
                UPDATE OR IGNORE \(table) SET app_key = (SELECT bundle_id FROM apps WHERE apps.app_key = \(table).app_key)
                WHERE app_key IN (\(stale));
                DELETE FROM \(table) WHERE app_key IN (\(stale));
                """)
            }
            try db.execute("""
            UPDATE events SET app_key = (SELECT bundle_id FROM apps WHERE apps.app_key = events.app_key)
            WHERE app_key IN (\(stale));
            INSERT OR IGNORE INTO apps (app_key, name, bundle_id, bundle_path, kind, last_seen)
            SELECT bundle_id, name, bundle_id, bundle_path, kind, last_seen FROM apps
            WHERE bundle_id IS NOT NULL AND bundle_id != app_key;
            DELETE FROM apps WHERE bundle_id IS NOT NULL AND bundle_id != app_key;
            INSERT OR REPLACE INTO meta (key, value) VALUES ('keys_by_bundle_id', '1');
            """)
        }
    }

    // MARK: Writing

    public func record(_ record: MinuteRecord, now: Date = Date()) throws {
        try self.record([record], now: now)
    }

    /// Writes several minutes in one transaction. Batching while no history is on screen means
    /// fewer disk writes and log flushes, which saves energy.
    public func record(_ records: [MinuteRecord], now: Date = Date()) throws {
        guard !records.isEmpty else { return }
        try db.transaction {
            for record in records {
                try insert(record)
            }
            if let latest = records.map(\.minute).max() {
                try rollUpHours(through: latest)
            }
        }
        if now.timeIntervalSince(lastPrune) > 3600 {
            try prune(now: now)
            lastPrune = now
        }
    }

    private func insert(_ record: MinuteRecord) throws {
        do {
            let upsertApp = try db.prepare("""
            INSERT INTO apps (app_key, name, bundle_id, bundle_path, kind, last_seen) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(app_key) DO UPDATE SET name = excluded.name, bundle_id = excluded.bundle_id,
                bundle_path = excluded.bundle_path, kind = excluded.kind, last_seen = excluded.last_seen
            """)
            let insertMinute = try db.prepare("""
            INSERT OR REPLACE INTO app_minutes
            (ts, app_key, cpu_avg, cpu_max, cpu_seconds, mem_avg, mem_max, disk_read, disk_write, energy, procs, samples)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """)
            for app in record.apps {
                let written = WrittenApp(name: app.name, bundleID: app.bundleID, bundlePath: app.bundlePath,
                                         kind: app.kind, hour: record.minute / 3600)
                if writtenApps[app.appKey] != written {
                    try upsertApp.run([.text(app.appKey), .text(app.name), app.bundleID.map(Statement.Value.text) ?? .null,
                                       app.bundlePath.map(Statement.Value.text) ?? .null, .text(app.kind.rawValue),
                                       .int(record.minute)])
                    writtenApps[app.appKey] = written
                }
                try insertMinute.run([.int(record.minute), .text(app.appKey), .double(app.cpuAverage),
                                      .double(app.cpuMax), .double(app.cpuSeconds), .double(app.memoryAverage),
                                      .double(app.memoryMax), .double(app.diskRead), .double(app.diskWrite),
                                      .double(app.energy), .int(Int64(app.processes)), .int(Int64(app.samples))])
            }
            let sys = record.system
            try db.prepare("""
            INSERT OR REPLACE INTO system_minutes
            (ts, cpu_avg, cpu_max, mem_used_avg, mem_used_max, mem_total, pressure_max, swap_used, net_in, net_out, samples)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """).run([.int(record.minute), .double(sys.cpuAverage), .double(sys.cpuMax),
                      .double(sys.memoryUsedAverage), .double(sys.memoryUsedMax), .double(sys.memoryTotal),
                      .int(Int64(sys.pressureMax.rawValue)), .double(sys.swapUsed), .double(sys.networkIn),
                      .double(sys.networkOut), .int(Int64(sys.samples))])
            try db.prepare("""
            INSERT OR REPLACE INTO power_minutes (ts, power_avg, power_max, app_power, battery_level, on_battery)
            VALUES (?, ?, ?, ?, ?, ?)
            """).run([.int(record.minute), sys.powerAverage.map(Statement.Value.double) ?? .null,
                      sys.powerMax.map(Statement.Value.double) ?? .null, .double(sys.appPower),
                      sys.batteryLevel.map(Statement.Value.double) ?? .null,
                      sys.onBattery.map { .int($0 ? 1 : 0) } ?? .null])
        }
    }

    /// Writes hourly roll-ups for every hour that ended at or before `minute`.
    private func rollUpHours(through minute: Int64) throws {
        let currentHour = minute / 3600 * 3600
        let last = try db.prepare("SELECT value FROM meta WHERE key = 'rolled_through'")
            .query { Int64($0.text(0) ?? "") }.first ?? nil
        var hour: Int64
        if let last {
            hour = last + 3600
        } else {
            let firstMinute = try db.prepare("SELECT MIN(ts) FROM system_minutes").query { $0.int(0) }.first ?? 0
            hour = firstMinute > 0 ? firstMinute / 3600 * 3600 : currentHour
        }
        // Never walk more than the retention window (e.g. after a long time without running).
        hour = max(hour, currentHour - Int64(retention.hours))
        while hour < currentHour {
            let range: [Statement.Value] = [.int(hour), .int(hour + 3600)]
            try db.prepare("""
            INSERT OR REPLACE INTO app_hours
            SELECT ?1, app_key, AVG(cpu_avg), MAX(cpu_max), SUM(cpu_seconds),
                   AVG(mem_avg), MAX(mem_max), AVG(disk_read), AVG(disk_write),
                   AVG(energy), MAX(procs), SUM(samples), COUNT(*)
            FROM app_minutes WHERE ts >= ?1 AND ts < ?2 GROUP BY app_key
            """).run(range)
            try db.prepare("""
            INSERT OR REPLACE INTO system_hours
            (ts, cpu_avg, cpu_max, mem_used_avg, mem_used_max, mem_total, pressure_max, swap_used, net_in, net_out, samples)
            SELECT ?1, AVG(cpu_avg), MAX(cpu_max),
                   AVG(mem_used_avg), MAX(mem_used_max), MAX(mem_total),
                   MAX(pressure_max), MAX(swap_used), AVG(net_in), AVG(net_out), SUM(samples)
            FROM system_minutes WHERE ts >= ?1 AND ts < ?2 HAVING COUNT(*) > 0
            """).run(range)
            try db.prepare("""
            INSERT OR REPLACE INTO power_hours
            SELECT ?1, AVG(power_avg), MAX(power_max), AVG(app_power), AVG(battery_level), MAX(on_battery), COUNT(power_avg)
            FROM power_minutes WHERE ts >= ?1 AND ts < ?2 HAVING COUNT(*) > 0
            """).run(range)
            hour += 3600
        }
        try db.prepare("INSERT OR REPLACE INTO meta (key, value) VALUES ('rolled_through', ?)")
            .run([.text(String(currentHour - 3600))])
    }

    /// Hours are normally summarized when the next one starts recording. If Pulse stopped partway through
    /// an hour and comes back a day or more later, that hour must be summarized before its minutes go.
    private func summarizeMinutes(before cutoff: Int64) throws {
        let first = try db.prepare("SELECT MIN(ts) FROM system_minutes").query { $0.int(0) }.first ?? 0
        guard first > 0, first < cutoff else { return }
        let last = try db.prepare("SELECT value FROM meta WHERE key = 'rolled_through'")
            .query { Int64($0.text(0) ?? "") }.first ?? nil
        // Through the hour the cutoff falls in, but never moving back over hours already summarized.
        let through = cutoff + 3600
        guard through / 3600 * 3600 - 3600 > last ?? 0 else { return }
        try db.transaction { try rollUpHours(through: through) }
    }

    public func prune(now: Date = Date()) throws {
        let current = now.timeIntervalSince1970
        try summarizeMinutes(before: Int64(current - retention.minutes))
        try db.prepare("DELETE FROM app_minutes WHERE ts < ?").run([.int(Int64(current - retention.minutes))])
        try db.prepare("DELETE FROM system_minutes WHERE ts < ?").run([.int(Int64(current - retention.minutes))])
        try db.prepare("DELETE FROM app_hours WHERE ts < ?").run([.int(Int64(current - retention.hours))])
        try db.prepare("DELETE FROM system_hours WHERE ts < ?").run([.int(Int64(current - retention.hours))])
        try db.prepare("DELETE FROM power_minutes WHERE ts < ?").run([.int(Int64(current - retention.minutes))])
        try db.prepare("DELETE FROM power_hours WHERE ts < ?").run([.int(Int64(current - retention.hours))])
        try db.prepare("DELETE FROM events WHERE ts < ?").run([.int(Int64(current - retention.events))])
        try db.prepare("DELETE FROM app_launches WHERE ts < ?").run([.int(Int64(current - retention.events))])
        try db.execute("DELETE FROM apps WHERE app_key NOT IN (SELECT app_key FROM app_hours) AND app_key NOT IN (SELECT app_key FROM app_minutes)")
        writtenApps = [:]
    }

    /// How long hourly summaries, alerts and launches are kept. Minute detail is always kept for
    /// about a day, because the 24-hour views need it. Older rows are removed straight away.
    public func setRetention(days: Int, now: Date = Date()) throws {
        let seconds = max(TimeInterval(days) * 86_400, retention.minutes)
        retention.hours = seconds
        retention.events = seconds
        try prune(now: now)
    }

    /// Records that an app was opened, so frequent relaunches (often crashes) can be spotted.
    public func recordLaunch(appKey: String, at date: Date = Date()) throws {
        try db.prepare("INSERT INTO app_launches (ts, app_key) VALUES (?, ?)")
            .run([.int(Int64(date.timeIntervalSince1970)), .text(appKey)])
    }

    public func launches(appKey: String, _ interval: DateInterval) throws -> [Date] {
        try db.prepare("SELECT ts FROM app_launches WHERE app_key = ? AND ts >= ? AND ts <= ? ORDER BY ts")
            .query([.text(appKey)] + range(interval)) { Date(timeIntervalSince1970: TimeInterval($0.int(0))) }
    }

    public func addEvent(kind: String, appKey: String?, title: String, message: String, at date: Date = Date()) throws {
        try db.prepare("INSERT INTO events (ts, kind, app_key, title, message) VALUES (?, ?, ?, ?, ?)")
            .run([.int(Int64(date.timeIntervalSince1970)), .text(kind), appKey.map(Statement.Value.text) ?? .null,
                  .text(title), .text(message)])
    }

    /// Permanently deletes all recorded history on this Mac.
    public func deleteAll() throws {
        try db.transaction {
            for table in ["apps", "app_minutes", "app_hours", "system_minutes", "system_hours", "power_minutes", "power_hours",
                          "events", "app_launches", "meta"] {
                try db.execute("DELETE FROM \(table)")
            }
        }
        writtenApps = [:]
        try db.execute("VACUUM")
    }

    // MARK: Reading

    /// Uses minute rows for spans up to 26 hours, hourly roll-ups beyond.
    private func usesMinutes(_ interval: DateInterval) -> Bool { interval.duration <= retention.minutes }

    public func systemSeries(_ interval: DateInterval) throws -> [SystemPoint] {
        let minutes = usesMinutes(interval)
        let table = minutes ? "system_minutes" : "system_hours"
        let power = minutes ? "power_minutes" : "power_hours"
        let powerMinutes = minutes ? "(p.power_avg IS NOT NULL)" : "p.power_minutes"
        // An hour covers as many minutes as the app recorded most often in it (macOS itself is always running).
        let recorded = minutes ? "1" : "IFNULL((SELECT MAX(h.minutes) FROM app_hours h WHERE h.ts = s.ts), 60)"
        return try db.prepare("""
        SELECT s.ts, s.cpu_avg, s.cpu_max, s.mem_used_avg, s.mem_total, s.pressure_max,
               p.power_avg, p.power_max, IFNULL(\(powerMinutes), 0), IFNULL(p.app_power, 0), p.battery_level, IFNULL(p.on_battery, 0),
               \(recorded)
        FROM \(table) s LEFT JOIN \(power) p ON p.ts = s.ts
        WHERE s.ts >= ? AND s.ts <= ? ORDER BY s.ts
        """).query(range(interval)) { row in
            SystemPoint(date: Date(timeIntervalSince1970: TimeInterval(row.int(0))), cpuAverage: row.double(1),
                        cpuMax: row.double(2), memoryUsed: row.double(3), memoryTotal: row.double(4),
                        pressure: MemoryPressure(rawValue: Int(row.int(5))) ?? .normal,
                        power: row.optionalDouble(6), powerMax: row.optionalDouble(7), powerMinutes: Int(row.int(8)),
                        appPower: row.double(9), batteryLevel: row.optionalDouble(10), onBattery: row.int(11) != 0,
                        minutes: Int(row.int(12)))
        }
    }

    public func appSeries(appKey: String, _ interval: DateInterval) throws -> [AppPoint] {
        let table = usesMinutes(interval) ? "app_minutes" : "app_hours"
        return try db.prepare("""
        SELECT ts, cpu_avg, cpu_max, mem_avg, mem_max, energy FROM \(table)
        WHERE app_key = ? AND ts >= ? AND ts <= ? ORDER BY ts
        """).query([.text(appKey)] + range(interval)) { row in
            AppPoint(date: Date(timeIntervalSince1970: TimeInterval(row.int(0))), cpuAverage: row.double(1),
                     cpuMax: row.double(2), memoryAverage: row.double(3), memoryMax: row.double(4),
                     energy: row.double(5))
        }
    }

    public func topApps(_ interval: DateInterval, limit: Int = 50, by ranking: AppRanking = .cpuTime) throws -> [AppUsageSummary] {
        let minutes = usesMinutes(interval)
        let table = minutes ? "app_minutes" : "app_hours"
        let active = minutes ? "COUNT(*)" : "SUM(m.minutes)"
        // Each minute counts equally; an hourly row counts for the minutes it covers.
        let memory = minutes ? "AVG(m.mem_avg)" : "SUM(m.mem_avg * m.minutes) / SUM(m.minutes)"
        let energy = minutes ? "AVG(m.energy)" : "SUM(m.energy * m.minutes) / SUM(m.minutes)"
        // Watts averaged over a minute, times one minute, is 1/60 of a watt-hour.
        let wattHours = minutes ? "SUM(m.energy) / 60.0" : "SUM(m.energy * m.minutes) / 60.0"
        let order = ranking == .cpuTime ? "SUM(m.cpu_seconds)" : wattHours
        return try db.prepare("""
        SELECT m.app_key, a.name, a.bundle_id, a.bundle_path, a.kind, SUM(m.cpu_seconds), MAX(m.cpu_max),
               \(memory), MAX(m.mem_max), \(energy), \(active), \(wattHours)
        FROM \(table) m JOIN apps a ON a.app_key = m.app_key
        WHERE m.ts >= ? AND m.ts <= ?
        GROUP BY m.app_key ORDER BY \(order) DESC LIMIT ?
        """).query(range(interval) + [.int(Int64(limit))], row: Self.summary)
    }

    /// The apps that used the most CPU (and memory) in the minute, or the hour when `hourly`, containing
    /// `date`: the answer to "what caused this spike?".
    public func appsAt(_ date: Date, hourly: Bool = false, limit: Int = 8) throws -> [AppUsageSummary] {
        let step: Int64 = hourly ? 3600 : 60
        let start = Int64(date.timeIntervalSince1970) / step * step
        let minutes = hourly ? "m.minutes" : "1"
        return try db.prepare("""
        SELECT m.app_key, a.name, a.bundle_id, a.bundle_path, a.kind, m.cpu_seconds, m.cpu_max,
               m.mem_avg, m.mem_max, m.energy, \(minutes), m.energy * \(minutes) / 60.0
        FROM \(hourly ? "app_hours" : "app_minutes") m JOIN apps a ON a.app_key = m.app_key
        WHERE m.ts = ? ORDER BY m.cpu_seconds DESC LIMIT ?
        """).query([.int(start), .int(Int64(limit))], row: Self.summary)
    }

    public func events(_ interval: DateInterval) throws -> [StoredEvent] {
        try db.prepare("""
        SELECT id, ts, kind, app_key, title, message FROM events WHERE ts >= ? AND ts <= ? ORDER BY ts DESC
        """).query(range(interval)) { row in
            StoredEvent(id: row.int(0), date: Date(timeIntervalSince1970: TimeInterval(row.int(1))),
                        kind: row.text(2) ?? "", appKey: row.text(3), title: row.text(4) ?? "",
                        message: row.text(5) ?? "")
        }
    }

    /// CSV of per-app rows, for export: one per minute up to a day, one per hour for longer ranges.
    public func exportCSV(_ interval: DateInterval) throws -> String {
        var lines = ["timestamp,app,bundle_id,kind,cpu_avg_percent,cpu_max_percent,cpu_seconds,memory_avg_bytes,memory_max_bytes,disk_read_bps,disk_write_bps,energy_w,processes,minutes"]
        let formatter = ISO8601DateFormatter()
        let source = exportSource(interval)
        let rows = try db.prepare("""
        SELECT m.ts, a.name, a.bundle_id, a.kind, m.cpu_avg, m.cpu_max, m.cpu_seconds, m.mem_avg, m.mem_max,
               m.disk_read, m.disk_write, m.energy, m.procs, \(source.minutes)
        FROM \(source.table) m JOIN apps a ON a.app_key = m.app_key
        WHERE m.ts >= ? AND m.ts <= ? ORDER BY m.ts, a.name
        """).query(range(interval)) { row -> String in
            func quoted(_ value: String?) -> String { "\"" + (value ?? "").replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
            let date = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(row.int(0))))
            return [date, quoted(row.text(1)), quoted(row.text(2)), row.text(3) ?? "",
                    String(format: "%.2f", row.double(4)), String(format: "%.2f", row.double(5)),
                    String(format: "%.2f", row.double(6)), String(Int64(row.double(7))), String(Int64(row.double(8))),
                    String(format: "%.0f", row.double(9)), String(format: "%.0f", row.double(10)),
                    String(format: "%.3f", row.double(11)), String(row.int(12)), String(row.int(13))].joined(separator: ",")
        }
        lines.append(contentsOf: rows)
        return lines.joined(separator: "\n") + "\n"
    }

    /// The same per-app rows as the CSV, plus whole-Mac rows, as JSON for scripts and spreadsheets.
    public func exportJSON(_ interval: DateInterval, now: Date = Date()) throws -> Data {
        let source = exportSource(interval)
        let apps = try db.prepare("""
        SELECT m.ts, a.name, a.bundle_id, a.kind, m.cpu_avg, m.cpu_max, m.cpu_seconds, m.mem_avg, m.mem_max,
               m.disk_read, m.disk_write, m.energy, m.procs, \(source.minutes)
        FROM \(source.table) m JOIN apps a ON a.app_key = m.app_key
        WHERE m.ts >= ? AND m.ts <= ? ORDER BY m.ts, a.name
        """).query(range(interval)) { row in
            ExportedAppMinute(timestamp: Date(timeIntervalSince1970: TimeInterval(row.int(0))), app: row.text(1) ?? "",
                              bundleID: row.text(2), kind: row.text(3) ?? "", cpuAveragePercent: row.double(4),
                              cpuMaxPercent: row.double(5), cpuSeconds: row.double(6), memoryAverageBytes: Int64(row.double(7)),
                              memoryMaxBytes: Int64(row.double(8)), diskReadBytesPerSecond: row.double(9),
                              diskWriteBytesPerSecond: row.double(10), powerWatts: row.double(11), processes: Int(row.int(12)),
                              minutes: Int(row.int(13)))
        }
        let system = try systemSeries(DateInterval(start: interval.start, end: interval.end))
            .map { point in
                ExportedSystemMinute(timestamp: point.date, cpuAveragePercent: point.cpuAverage, cpuMaxPercent: point.cpuMax,
                                     memoryUsedBytes: Int64(point.memoryUsed), memoryTotalBytes: Int64(point.memoryTotal),
                                     memoryPressure: point.pressure.label, macPowerWatts: point.power,
                                     appPowerWatts: point.appPower, batteryLevel: point.batteryLevel, minutes: point.minutes)
            }
        let export = HistoryExport(exportedAt: now, start: interval.start, end: interval.end,
                                   resolution: usesMinutes(interval) ? "minute" : "hour", system: system, apps: apps)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(export)
    }

    private func exportSource(_ interval: DateInterval) -> (table: String, minutes: String) {
        usesMinutes(interval) ? ("app_minutes", "1") : ("app_hours", "m.minutes")
    }

    /// Size on disk including the write-ahead log.
    public nonisolated func sizeOnDisk() -> UInt64 {
        [url.path, url.path + "-wal", url.path + "-shm"].reduce(0) { total, path in
            total + ((try? FileManager.default.attributesOfItem(atPath: path)[.size] as? UInt64) ?? 0)
        }
    }

    private func range(_ interval: DateInterval) -> [Statement.Value] {
        [.int(Int64(interval.start.timeIntervalSince1970)), .int(Int64(interval.end.timeIntervalSince1970))]
    }

    private static func summary(_ row: Statement) -> AppUsageSummary {
        AppUsageSummary(appKey: row.text(0) ?? "", name: row.text(1) ?? "", bundleID: row.text(2),
                        bundlePath: row.text(3), kind: ProcessKind(rawValue: row.text(4) ?? "") ?? .background,
                        cpuSeconds: row.double(5), cpuMax: row.double(6), memoryAverage: row.double(7),
                        memoryMax: row.double(8), energyAverage: row.double(9), activeMinutes: Int(row.double(10)),
                        energyWattHours: row.double(11))
    }
}

/// The JSON export format. Field names are stable so scripts can rely on them.
struct HistoryExport: Codable {
    var exportedAt: Date
    var start: Date
    var end: Date
    /// What one row covers: "minute" for ranges up to a day, otherwise "hour".
    var resolution: String
    var system: [ExportedSystemMinute]
    var apps: [ExportedAppMinute]
}

struct ExportedSystemMinute: Codable {
    var timestamp: Date
    var cpuAveragePercent: Double
    var cpuMaxPercent: Double
    var memoryUsedBytes: Int64
    var memoryTotalBytes: Int64
    var memoryPressure: String
    var macPowerWatts: Double?
    var appPowerWatts: Double
    var batteryLevel: Double?
    /// Minutes recorded in this row (1 for a minute row, up to 60 for an hour).
    var minutes: Int
}

struct ExportedAppMinute: Codable {
    var timestamp: Date
    var app: String
    var bundleID: String?
    var kind: String
    var cpuAveragePercent: Double
    var cpuMaxPercent: Double
    var cpuSeconds: Double
    var memoryAverageBytes: Int64
    var memoryMaxBytes: Int64
    var diskReadBytesPerSecond: Double
    var diskWriteBytesPerSecond: Double
    var powerWatts: Double
    var processes: Int
    var minutes: Int
}
