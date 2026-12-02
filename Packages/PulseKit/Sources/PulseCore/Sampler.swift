import Darwin
import Foundation

/// Takes periodic snapshots of every process and the whole Mac.
///
/// Rates (CPU %, disk, energy, network) are deltas between consecutive samples, so the
/// first sample after `init` or `reset()` is a baseline with zero rates.
public actor Sampler {
    private struct Previous {
        var cpuNanoseconds: UInt64
        var diskRead: UInt64
        var diskWrite: UInt64
        var energy: UInt64
    }

    private struct BundleInfo {
        var name: String
        var bundleID: String?
    }

    private struct Group {
        var key: String
        var name: String
        var bundleID: String?
        var bundlePath: String?
        var hasRegularApp = false
        var isSystemPath = true
        var ownedByUser = false
        var processKeys: [ProcessKey] = []
        var threads = 0
        var cpu = 0.0
        var cpuTime = 0.0
        var memory: UInt64 = 0
        var read = 0.0
        var write = 0.0
        var energy = 0.0
        var launch = Date.distantFuture
        var accessible = true
        var containsSelf = false
        var containsControllable = false
        var containsOtherUser = false

        /// Pulse's own group is never quit from Pulse; otherwise the group is controllable when
        /// any of its processes is.
        var restriction: ControlRestriction {
            if containsSelf { return .isSelf }
            if containsControllable { return .none }
            return containsOtherUser ? .otherUser : .protectedSystem
        }
    }

    /// Facts about a process instance that never change while it runs, computed once.
    private struct Identity {
        var path: String?
        var name: String
        var isSystemPath: Bool
        /// App bundle the process is attributed to (via its responsible process or its own path).
        var bundlePath: String?
        var groupKey: String
        var restriction: ControlRestriction
        var detail: String?
        var workingDirectory: String?
    }

    private var identities: [ProcessKey: Identity] = [:]
    private var previous: [ProcessKey: Previous] = [:]
    private var previousUptime: UInt64?
    /// Whole-Mac readings that match the process scan's interval.
    private var system: SystemSampler
    /// A separate whole-Mac reader for `sampleSystem()`, so light readings between scans don't
    /// shorten the interval the next full snapshot's system figures cover.
    private var lightSystem: SystemSampler
    private var bundles: [String: BundleInfo] = [:]
    private var browserSites = BrowserSites()
    private var userNames: [UInt32: String] = [:]
    private var slowTick = 0
    private var cachedDisk: DiskStats?
    private var cachedDiskDate = Date.distantPast
    private var cachedBattery: BatteryStats?
    private var cachedHealth: BatteryHealth?
    private var powerMeter = PowerMeter()
    private var cachedPower: Double?
    private var lastPowerRead = Date.distantPast

    private let currentUID = getuid()
    private let ownPID = getpid()
    /// Gaps longer than this (sleep, a stalled loop) produce a baseline sample instead of misleading averages.
    private let maximumGap: TimeInterval

    public init(maximumGap: TimeInterval = 60) {
        self.maximumGap = maximumGap
        system = SystemSampler(maximumGap: maximumGap)
        lightSystem = SystemSampler(maximumGap: maximumGap)
    }

    /// Forget previous counters, e.g. after the Mac wakes from sleep.
    public func reset() {
        previous.removeAll()
        powerMeter = PowerMeter()
        lastPowerRead = .distantPast
        previousUptime = nil
        system.reset()
        lightSystem.reset()
    }

    /// A cheap whole-Mac reading (no process scan) for the menu bar between full samples.
    public func sampleSystem() -> (stats: SystemStats, isBaseline: Bool) {
        let reading = lightSystem.sample()
        return (reading.stats, reading.isBaseline)
    }

    /// A full snapshot of every process and the whole Mac.
    /// - Parameter forDisplay: whether the snapshot will be shown on screen. Details only shown on
    ///   screen are skipped otherwise: thread counts (one extra system call per process) and free disk
    ///   space (about 10 ms, because macOS computes purgeable space).
    public func sample(guiApps: [Int32: GUIAppInfo] = [:], forDisplay: Bool = true) -> Snapshot {
        let now = Date()
        let uptime = DispatchTime.now().uptimeNanoseconds
        var elapsed: TimeInterval = 0
        if let previousUptime, uptime > previousUptime {
            elapsed = TimeInterval(uptime - previousUptime) / 1e9
        }
        let isBaseline = elapsed <= 0.05 || elapsed > maximumGap
        let elapsedNanoseconds = Double(uptime &- (previousUptime ?? uptime))
        previousUptime = uptime

        let raw = ProcessEnumerator.listAll()
        let guiByBundle = Dictionary(
            guiApps.values.compactMap { app in app.bundlePath.map { ($0, app) } },
            uniquingKeysWith: { first, second in first.isRegular ? first : second }
        )

        // Pass 1: paths, so new processes' responsible processes can be resolved to their bundles.
        // Known processes reuse their cached path (even when it was unreadable), so this costs
        // almost nothing once every process has been seen.
        var pathByPID: [Int32: String] = [:]
        pathByPID.reserveCapacity(raw.count)
        for process in raw {
            let key = ProcessKey(pid: process.pid, startTime: process.startMicros)
            if let identity = identities[key] {
                if let path = identity.path { pathByPID[process.pid] = path }
            } else if let path = ProcessEnumerator.path(of: process.pid) {
                pathByPID[process.pid] = path
            }
        }
        var liveIdentities: [ProcessKey: Identity] = [:]
        liveIdentities.reserveCapacity(raw.count)

        var current: [ProcessKey: Previous] = [:]
        // Sites shared by a browser (Oriv) for its content processes, read once per app per sample.
        var sharedSites: [String: [Int32: [String]]?] = [:]
        var processes: [ProcessSample] = []
        processes.reserveCapacity(raw.count)
        var groups: [String: Group] = [:]
        var totalThreads = 0
        let maxCPU = Double(max(ProcessInfo.processInfo.processorCount, 1)) * 100

        // Pass 2: usage and attribution.
        for process in raw {
            let key = ProcessKey(pid: process.pid, startTime: process.startMicros)
            let identity = identities[key] ?? makeIdentity(process, key: key, pathByPID: pathByPID)
            liveIdentities[key] = identity
            let path = identity.path
            let name = identity.name
            let usage = ProcessEnumerator.usage(of: process.pid)
            let threads = usage == nil || !forDisplay ? 0 : (ProcessEnumerator.threadCount(of: process.pid) ?? 0)
            totalThreads += threads

            var cpu = 0.0, read = 0.0, write = 0.0, energy = 0.0
            if let usage {
                current[key] = Previous(cpuNanoseconds: usage.cpuNanoseconds, diskRead: usage.diskRead,
                                        diskWrite: usage.diskWrite, energy: usage.energy)
                if !isBaseline, let old = previous[key], elapsedNanoseconds > 0 {
                    let seconds = elapsedNanoseconds / 1e9
                    if usage.cpuNanoseconds >= old.cpuNanoseconds {
                        cpu = min(Double(usage.cpuNanoseconds - old.cpuNanoseconds) / elapsedNanoseconds * 100, maxCPU)
                    }
                    if usage.diskRead >= old.diskRead { read = Double(usage.diskRead - old.diskRead) / seconds }
                    if usage.diskWrite >= old.diskWrite { write = Double(usage.diskWrite - old.diskWrite) / seconds }
                    if usage.energy >= old.energy {
                        energy = Double(usage.energy - old.energy) / 1e9 / seconds
                    }
                }
            }

            let gui = guiApps[process.pid]
            let isSystemPath = identity.isSystemPath
            let kind: ProcessKind
            if gui?.isRegular == true {
                kind = .app
            } else if process.uid != currentUID || isSystemPath {
                kind = .system
            } else {
                kind = .background
            }
            let restriction = identity.restriction

            let bundlePath = identity.bundlePath
            let groupKey = identity.groupKey
            let groupName: String
            var bundleID: String?
            if let bundlePath {
                if let app = guiByBundle[bundlePath] {
                    groupName = app.name
                    bundleID = app.bundleID
                } else {
                    let info = bundleInfo(at: bundlePath)
                    groupName = info.name
                    bundleID = info.bundleID
                }
            } else {
                groupName = name
            }

            var group = groups[groupKey] ?? Group(key: groupKey, name: groupName, bundleID: bundleID, bundlePath: bundlePath)
            group.processKeys.append(key)
            group.threads += threads
            group.cpu += cpu
            group.cpuTime += Double(usage?.cpuNanoseconds ?? 0) / 1e9
            group.memory += usage?.footprint ?? 0
            group.read += read
            group.write += write
            group.energy += energy
            group.launch = min(group.launch, Date(timeIntervalSince1970: TimeInterval(process.startMicros) / 1e6))
            group.accessible = group.accessible && usage != nil
            if gui?.isRegular == true || guiByBundle[bundlePath ?? ""]?.isRegular == true { group.hasRegularApp = true }
            if !isSystemPath { group.isSystemPath = false }
            if process.uid == currentUID { group.ownedByUser = true }
            switch restriction {
            case .isSelf: group.containsSelf = true
            case .none: group.containsControllable = true
            case .otherUser: group.containsOtherUser = true
            case .protectedSystem: break
            }
            groups[groupKey] = group

            var detail = identity.detail
            if forDisplay, name == BrowserSites.webContentName, let bundleID {
                if sharedSites[bundleID] == nil { sharedSites[bundleID] = .some(browserSites.sites(forBundleID: bundleID)) }
                if let label = BrowserSites.detail(pid: process.pid, shared: sharedSites[bundleID] ?? nil) { detail = label }
            }

            processes.append(ProcessSample(
                key: key, parentPID: process.parentPID, name: name, path: path, uid: process.uid,
                userName: userName(for: process.uid),
                startDate: Date(timeIntervalSince1970: TimeInterval(process.startMicros) / 1e6),
                kind: kind, appKey: groupKey, appName: groupName, isAccessible: usage != nil,
                cpuPercent: cpu, cpuTime: Double(usage?.cpuNanoseconds ?? 0) / 1e9,
                memoryBytes: usage?.footprint ?? 0, threadCount: threads,
                diskReadRate: read, diskWriteRate: write, energyRate: energy, restriction: restriction,
                detail: detail, workingDirectory: identity.workingDirectory
            ))
        }
        previous = current
        identities = liveIdentities

        let apps = groups.values.map { group in
            let kind: ProcessKind = group.hasRegularApp ? .app
                : (group.isSystemPath || !group.ownedByUser ? .system : .background)
            return AppSample(
                key: group.key, name: group.name, bundleID: group.bundleID, bundlePath: group.bundlePath,
                kind: kind, processKeys: group.processKeys, threadCount: group.threads,
                cpuPercent: group.cpu, cpuTime: group.cpuTime, memoryBytes: group.memory,
                diskReadRate: group.read, diskWriteRate: group.write, energyRate: group.energy,
                launchDate: group.launch, isAccessible: group.accessible, restriction: group.restriction
            )
        }

        var system = self.system.sample().stats
        if isBaseline {
            system.networkInRate = 0
            system.networkOutRate = 0
        }
        // Disk capacity and battery change slowly; refresh them every few samples.
        if slowTick % 12 == 0 {
            cachedBattery = SystemProbe.battery()
            cachedHealth = cachedBattery == nil ? nil : BatteryRegistry.health()
        }
        // The power meter refreshes about once a minute, so reading it more often than this gains nothing.
        if now.timeIntervalSince(lastPowerRead) >= 10 {
            cachedPower = powerMeter.read()
            lastPowerRead = now
        }
        if forDisplay, now.timeIntervalSince(cachedDiskDate) >= 60 {
            cachedDisk = SystemProbe.disk()
            cachedDiskDate = now
        }
        slowTick &+= 1
        system.disk = cachedDisk
        system.battery = cachedBattery
        system.batteryHealth = cachedHealth
        system.power = cachedPower
        system.processCount = raw.count
        system.threadCount = totalThreads

        return Snapshot(date: now, interval: isBaseline ? 0 : elapsed, isBaseline: isBaseline,
                        system: system, processes: processes, apps: apps)
    }

    private func makeIdentity(_ process: RawProcess, key: ProcessKey, pathByPID: [Int32: String]) -> Identity {
        let path = pathByPID[process.pid]
        let name = process.pid == 0 ? "kernel_task" : AppAttribution.executableName(path: path, fallback: process.shortName)
        // Attribution: the responsible process's app bundle, then the process's own bundle, then its executable.
        var bundlePath: String?
        if let responsible = ResponsibleProcess.pid(for: process.pid), responsible != process.pid,
           let responsiblePath = pathByPID[responsible] {
            bundlePath = AppAttribution.outermostAppBundle(in: responsiblePath)
        }
        if bundlePath == nil, let path {
            bundlePath = AppAttribution.outermostAppBundle(in: path)
        }
        // Apps are keyed by bundle ID so history survives moving or updating the app.
        let groupKey = bundlePath.flatMap { bundleInfo(at: $0).bundleID } ?? bundlePath
            ?? AppAttribution.executableKey(path: path, name: name)
        let restriction = ProcessGuard.restriction(pid: process.pid, uid: process.uid, name: name,
                                                   currentUID: currentUID, ownPID: ownPID)
        // Command lines are only readable for the user's own processes; read once per process.
        var detail: String?
        var workingDirectory: String?
        // macOS's own processes are described by name instead: their arguments ("agent", "daemon") say
        // nothing useful.
        if AppAttribution.isSystemPath(path) {
            detail = ProcessDetails.systemHelper(name: name, path: path, forApp: bundlePath != nil)
        } else if process.uid == currentUID, process.pid != ownPID, let arguments = ProcessDetails.arguments(of: process.pid) {
            let isInAppBundle = path.map { AppAttribution.outermostAppBundle(in: $0) != nil } ?? false
            detail = ProcessDetails.describe(arguments: arguments, isInAppBundle: isInAppBundle)
            if !isInAppBundle { workingDirectory = ProcessDetails.workingDirectory(of: process.pid) }
        }
        return Identity(path: path, name: name, isSystemPath: AppAttribution.isSystemPath(path), bundlePath: bundlePath,
                        groupKey: groupKey, restriction: restriction, detail: detail, workingDirectory: workingDirectory)
    }

    private func bundleInfo(at path: String) -> BundleInfo {
        if let cached = bundles[path] { return cached }
        let info = Bundle(path: path)?.infoDictionary
        let result = BundleInfo(name: AppAttribution.displayName(forBundleAt: path, info: info),
                                bundleID: info?["CFBundleIdentifier"] as? String)
        bundles[path] = result
        return result
    }

    private func userName(for uid: UInt32) -> String {
        if let cached = userNames[uid] { return cached }
        var name = String(uid)
        if let entry = getpwuid(uid), let raw = entry.pointee.pw_name {
            name = String(cString: raw)
        }
        userNames[uid] = name
        return name
    }
}
