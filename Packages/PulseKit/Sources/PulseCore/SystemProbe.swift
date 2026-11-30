import Darwin
import Foundation
import IOKit.ps

struct CoreTicks: Sendable, Equatable {
    var user: UInt64
    var system: UInt64
    var nice: UInt64
    var idle: UInt64

    var busy: UInt64 { user &+ system &+ nice }
    var total: UInt64 { busy &+ idle }
}

/// Whole-machine readings: CPU ticks, memory, swap, pressure, network, disk, battery, thermal.
enum SystemProbe {
    private static let host = mach_host_self()

    static func cpuTicks() -> [CoreTicks] {
        var coreCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &coreCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer {
            let bytes = vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), bytes)
        }
        let stride = Int(CPU_STATE_MAX)
        return (0..<Int(coreCount)).map { core in
            let base = core * stride
            func value(_ state: Int32) -> UInt64 { UInt64(UInt32(bitPattern: info[base + Int(state)])) }
            return CoreTicks(user: value(CPU_STATE_USER), system: value(CPU_STATE_SYSTEM),
                             nice: value(CPU_STATE_NICE), idle: value(CPU_STATE_IDLE))
        }
    }

    /// Busy percentage between two tick readings. Tick counters are 32-bit and may wrap.
    static func cpuStats(previous: [CoreTicks], current: [CoreTicks], efficiency: Int, performance: Int) -> CPUStats {
        guard previous.count == current.count, !current.isEmpty else {
            return CPUStats(efficiencyCoreCount: efficiency, performanceCoreCount: performance)
        }
        var cores: [Double] = []
        var busy: UInt64 = 0, total: UInt64 = 0, user: UInt64 = 0, system: UInt64 = 0
        for (old, new) in zip(previous, current) {
            let dUser = UInt64(UInt32(truncatingIfNeeded: new.user &- old.user))
            let dSystem = UInt64(UInt32(truncatingIfNeeded: new.system &- old.system))
            let dNice = UInt64(UInt32(truncatingIfNeeded: new.nice &- old.nice))
            let dIdle = UInt64(UInt32(truncatingIfNeeded: new.idle &- old.idle))
            let coreBusy = dUser + dSystem + dNice
            let coreTotal = coreBusy + dIdle
            cores.append(coreTotal == 0 ? 0 : Double(coreBusy) / Double(coreTotal) * 100)
            busy += coreBusy
            total += coreTotal
            user += dUser + dNice
            system += dSystem
        }
        guard total > 0 else { return CPUStats(cores: cores, efficiencyCoreCount: efficiency, performanceCoreCount: performance) }
        return CPUStats(total: Double(busy) / Double(total) * 100,
                        user: Double(user) / Double(total) * 100,
                        system: Double(system) / Double(total) * 100,
                        cores: cores, efficiencyCoreCount: efficiency, performanceCoreCount: performance)
    }

    static func intSysctl(_ name: String) -> Int? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        switch size {
        case 4: return Int(Int32(truncatingIfNeeded: value))
        default: return Int(value)
        }
    }

    /// (efficiency, performance) logical core counts on Apple silicon; (0, all) elsewhere.
    static let coreLayout: (efficiency: Int, performance: Int) = {
        let levels = intSysctl("hw.nperflevels") ?? 1
        guard levels >= 2 else { return (0, ProcessInfo.processInfo.processorCount) }
        let performance = intSysctl("hw.perflevel0.logicalcpu") ?? 0
        let efficiency = intSysctl("hw.perflevel1.logicalcpu") ?? 0
        return (efficiency, performance)
    }()

    static func memory() -> MemoryStats {
        var result = MemoryStats()
        result.total = ProcessInfo.processInfo.physicalMemory

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        if status == KERN_SUCCESS {
            let page = UInt64(getpagesize())
            let internalPages = UInt64(stats.internal_page_count)
            let purgeable = UInt64(stats.purgeable_count)
            result.app = (internalPages > purgeable ? internalPages - purgeable : 0) * page
            result.wired = UInt64(stats.wire_count) * page
            result.compressed = UInt64(stats.compressor_page_count) * page
            result.cached = (UInt64(stats.external_page_count) + purgeable) * page
            result.used = min(result.app + result.wired + result.compressed, result.total)
        }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
            result.swapUsed = swap.xsu_used
            result.swapTotal = swap.xsu_total
        }

        if let level = intSysctl("kern.memorystatus_vm_pressure_level") {
            result.pressure = MemoryPressure(rawValue: level) ?? (level >= 4 ? .critical : .normal)
        }
        return result
    }

    /// Total bytes in/out across physical (Ethernet and Wi-Fi) interfaces, 64-bit counters.
    static func networkBytes() -> (received: UInt64, sent: UInt64) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return (0, 0) }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return (0, 0) }
        var received: UInt64 = 0, sent: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            var offset = 0
            let headerSize = MemoryLayout<if_msghdr>.size
            while offset + headerSize <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let messageLength = Int(header.ifm_msglen)
                guard messageLength > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2,
                   offset + MemoryLayout<if_msghdr2>.size <= length {
                    let info = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    let isLoopback = (info.ifm_flags & IFF_LOOPBACK) != 0
                    if !isLoopback, Int32(info.ifm_data.ifi_type) == IFT_ETHER {
                        received &+= info.ifm_data.ifi_ibytes
                        sent &+= info.ifm_data.ifi_obytes
                    }
                }
                offset += messageLength
            }
        }
        return (received, sent)
    }

    static func disk() -> DiskStats? {
        let url = URL(fileURLWithPath: "/")
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey,
                                                              .volumeTotalCapacityKey]),
              let total = values.volumeTotalCapacity,
              let free = values.volumeAvailableCapacityForImportantUsage else { return nil }
        return DiskStats(free: UInt64(max(free, 0)), total: UInt64(max(total, 0)))
    }

    static func battery() -> BatteryStats? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maximum = max(description[kIOPSMaxCapacityKey] as? Int ?? 100, 1)
            let charging = description[kIOPSIsChargingKey] as? Bool ?? false
            let onAC = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let remaining = description[kIOPSTimeToEmptyKey] as? Int
            return BatteryStats(level: Double(current) / Double(maximum), isCharging: charging,
                                isOnACPower: onAC, minutesRemaining: (remaining ?? -1) > 0 ? remaining : nil)
        }
        return nil
    }

    static func thermal() -> ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .nominal
        }
    }
}
