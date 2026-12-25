import Foundation

/// Identifies one process instance. The start time guards against PID reuse.
public struct ProcessKey: Hashable, Sendable, Codable {
    public let pid: Int32
    /// Microseconds since 1970 at which the process started.
    public let startTime: UInt64

    public init(pid: Int32, startTime: UInt64) {
        self.pid = pid
        self.startTime = startTime
    }
}

public enum ProcessKind: String, Sendable, Codable, CaseIterable {
    /// A regular app with a user interface.
    case app
    /// A process owned by the current user that is not an app (helpers, CLIs, agents).
    case background
    /// An operating-system process.
    case system

    public var label: String {
        switch self {
        case .app: "App"
        case .background: "Background"
        case .system: "System"
        }
    }
}

/// Why a process cannot be quit from Pulse.
public enum ControlRestriction: String, Sendable, Codable, Equatable {
    case none
    /// Critical to macOS; quitting it would log the user out or destabilise the Mac.
    case protectedSystem
    /// Owned by another user or by the system; needs an admin helper (planned for v3).
    case otherUser
    /// Oriv Pulse itself.
    case isSelf

    public var explanation: String? {
        switch self {
        case .none: nil
        case .protectedSystem: "macOS needs this process to keep running."
        case .otherUser: "This process belongs to the system. Quitting it needs administrator access."
        case .isSelf: "This is Oriv Pulse."
        }
    }
}

public struct ProcessSample: Identifiable, Hashable, Sendable {
    public var id: ProcessKey { key }
    public let key: ProcessKey
    public var pid: Int32 { key.pid }
    public let parentPID: Int32
    public let name: String
    public let path: String?
    public let uid: UInt32
    public let userName: String
    public let startDate: Date
    public let kind: ProcessKind
    /// Key of the app group this process is attributed to.
    public let appKey: String
    public let appName: String
    /// False when macOS does not let a non-admin app read this process's usage.
    public let isAccessible: Bool
    /// Percent of one CPU core (can exceed 100 on multi-core work), like Activity Monitor.
    public let cpuPercent: Double
    public let cpuTime: TimeInterval
    /// Physical memory footprint in bytes (Activity Monitor's "Memory").
    public let memoryBytes: UInt64
    public let threadCount: Int
    public let diskReadRate: Double
    public let diskWriteRate: Double
    /// Estimated power in watts, from the kernel's energy accounting.
    public let energyRate: Double
    public let restriction: ControlRestriction
    /// What the process is doing, e.g. "Renderer", "Network" or "node vite dev" (see `ProcessDetails`).
    public let detail: String?
    /// The folder a command is running in, for processes outside app bundles.
    public let workingDirectory: String?

    public init(
        key: ProcessKey, parentPID: Int32, name: String, path: String?, uid: UInt32, userName: String,
        startDate: Date, kind: ProcessKind, appKey: String, appName: String, isAccessible: Bool,
        cpuPercent: Double, cpuTime: TimeInterval, memoryBytes: UInt64, threadCount: Int,
        diskReadRate: Double, diskWriteRate: Double, energyRate: Double, restriction: ControlRestriction,
        detail: String? = nil, workingDirectory: String? = nil
    ) {
        self.key = key
        self.parentPID = parentPID
        self.name = name
        self.path = path
        self.uid = uid
        self.userName = userName
        self.startDate = startDate
        self.kind = kind
        self.appKey = appKey
        self.appName = appName
        self.isAccessible = isAccessible
        self.cpuPercent = cpuPercent
        self.cpuTime = cpuTime
        self.memoryBytes = memoryBytes
        self.threadCount = threadCount
        self.diskReadRate = diskReadRate
        self.diskWriteRate = diskWriteRate
        self.energyRate = energyRate
        self.restriction = restriction
        self.detail = detail
        self.workingDirectory = workingDirectory
    }
}

/// All processes attributed to one app (for example Chrome plus its helpers).
public struct AppSample: Identifiable, Hashable, Sendable {
    public var id: String { key }
    public let key: String
    public let name: String
    public let bundleID: String?
    public let bundlePath: String?
    public let kind: ProcessKind
    public let processKeys: [ProcessKey]
    public let threadCount: Int
    public let cpuPercent: Double
    public let cpuTime: TimeInterval
    public let memoryBytes: UInt64
    public let diskReadRate: Double
    public let diskWriteRate: Double
    public let energyRate: Double
    public let launchDate: Date
    /// True when usage of every process in the group could be read.
    public let isAccessible: Bool
    /// The most permissive restriction across the group's processes.
    public let restriction: ControlRestriction

    public var processCount: Int { processKeys.count }
    public var isControllable: Bool { restriction == .none }

    public init(
        key: String, name: String, bundleID: String?, bundlePath: String?, kind: ProcessKind,
        processKeys: [ProcessKey], threadCount: Int, cpuPercent: Double, cpuTime: TimeInterval,
        memoryBytes: UInt64, diskReadRate: Double, diskWriteRate: Double, energyRate: Double,
        launchDate: Date, isAccessible: Bool, restriction: ControlRestriction
    ) {
        self.key = key
        self.name = name
        self.bundleID = bundleID
        self.bundlePath = bundlePath
        self.kind = kind
        self.processKeys = processKeys
        self.threadCount = threadCount
        self.cpuPercent = cpuPercent
        self.cpuTime = cpuTime
        self.memoryBytes = memoryBytes
        self.diskReadRate = diskReadRate
        self.diskWriteRate = diskWriteRate
        self.energyRate = energyRate
        self.launchDate = launchDate
        self.isAccessible = isAccessible
        self.restriction = restriction
    }
}

public struct CPUStats: Hashable, Sendable {
    /// Whole-machine busy percentage, 0–100.
    public var total: Double
    public var user: Double
    public var system: Double
    /// Busy percentage per logical core, 0–100, in kernel order.
    public var cores: [Double]
    public var efficiencyCoreCount: Int
    public var performanceCoreCount: Int

    public init(total: Double = 0, user: Double = 0, system: Double = 0, cores: [Double] = [],
                efficiencyCoreCount: Int = 0, performanceCoreCount: Int = 0) {
        self.total = total
        self.user = user
        self.system = system
        self.cores = cores
        self.efficiencyCoreCount = efficiencyCoreCount
        self.performanceCoreCount = performanceCoreCount
    }
}

public enum MemoryPressure: Int, Sendable, Codable, Comparable, CaseIterable {
    case normal = 1
    case warning = 2
    case critical = 4

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public var label: String {
        switch self {
        case .normal: "Normal"
        case .warning: "Elevated"
        case .critical: "Critical"
        }
    }
}

public struct MemoryStats: Hashable, Sendable {
    public var total: UInt64 = 0
    /// App + wired + compressed, matching Activity Monitor's "Memory Used".
    public var used: UInt64 = 0
    public var app: UInt64 = 0
    public var wired: UInt64 = 0
    public var compressed: UInt64 = 0
    /// File cache macOS can reclaim instantly.
    public var cached: UInt64 = 0
    public var swapUsed: UInt64 = 0
    public var swapTotal: UInt64 = 0
    public var pressure: MemoryPressure = .normal

    public init() {}

    public var usedFraction: Double { total == 0 ? 0 : Double(used) / Double(total) }
}

public struct BatteryStats: Hashable, Sendable {
    public var level: Double
    public var isCharging: Bool
    public var isOnACPower: Bool
    public var minutesRemaining: Int?

    public init(level: Double, isCharging: Bool, isOnACPower: Bool, minutesRemaining: Int?) {
        self.level = level
        self.isCharging = isCharging
        self.isOnACPower = isOnACPower
        self.minutesRemaining = minutesRemaining
    }
}

public enum ThermalLevel: Int, Sendable, Codable, Comparable {
    case nominal, fair, serious, critical

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public var label: String {
        switch self {
        case .nominal: "Normal"
        case .fair: "Warm"
        case .serious: "Hot"
        case .critical: "Throttling"
        }
    }
}

public struct DiskStats: Hashable, Sendable {
    public var free: UInt64
    public var total: UInt64

    public init(free: UInt64, total: UInt64) {
        self.free = free
        self.total = total
    }

    /// Below this share of free space the disk counts as low, and below `criticalFreeFraction` as critical.
    public static let lowFreeFraction = 0.12
    public static let criticalFreeFraction = 0.05

    public var freeFraction: Double { total == 0 ? 1 : Double(free) / Double(total) }
}

public struct SystemStats: Hashable, Sendable {
    public var cpu = CPUStats()
    public var memory = MemoryStats()
    public var battery: BatteryStats?
    /// Battery condition and the connected charger (MacBooks).
    public var batteryHealth: BatteryHealth?
    /// Whole-Mac power in watts, measured by the battery's power meter. Nil on Macs without one.
    public var power: Double?
    public var thermal: ThermalLevel = .nominal
    public var disk: DiskStats?
    public var networkInRate: Double = 0
    public var networkOutRate: Double = 0
    public var uptime: TimeInterval = 0
    public var processCount = 0
    public var threadCount = 0

    public init() {}
}

/// One complete reading of the Mac.
public struct Snapshot: Sendable {
    public let date: Date
    /// Seconds since the previous sample (0 for the first, baseline sample).
    public let interval: TimeInterval
    /// True when there was no usable previous sample, so rates are zero.
    public let isBaseline: Bool
    public let system: SystemStats
    public let processes: [ProcessSample]
    public let apps: [AppSample]

    public init(date: Date, interval: TimeInterval, isBaseline: Bool, system: SystemStats,
                processes: [ProcessSample], apps: [AppSample]) {
        self.date = date
        self.interval = interval
        self.isBaseline = isBaseline
        self.system = system
        self.processes = processes
        self.apps = apps
    }

    public static let empty = Snapshot(date: .distantPast, interval: 0, isBaseline: true,
                                       system: SystemStats(), processes: [], apps: [])
}

/// What the UI layer knows about a running GUI app (from NSWorkspace).
public struct GUIAppInfo: Sendable, Hashable {
    public let pid: Int32
    public let name: String
    public let bundleID: String?
    public let bundlePath: String?
    public let isRegular: Bool

    public init(pid: Int32, name: String, bundleID: String?, bundlePath: String?, isRegular: Bool) {
        self.pid = pid
        self.name = name
        self.bundleID = bundleID
        self.bundlePath = bundlePath
        self.isRegular = isRegular
    }
}
