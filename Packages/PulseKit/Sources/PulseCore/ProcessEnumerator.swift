import Darwin
import Foundation

/// Converts Mach absolute-time ticks to nanoseconds.
///
/// On Apple silicon, `rusage_info` CPU times are reported in Mach ticks (125/3 ns each),
/// not nanoseconds. Skipping this conversion makes CPU usage read about 40× too low.
public enum MachTime {
    public static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(max(info.denom, 1)))
    }()

    public static func nanoseconds(fromTicks ticks: UInt64) -> UInt64 {
        nanoseconds(fromTicks: ticks, numer: timebase.numer, denom: timebase.denom)
    }

    public static func nanoseconds(fromTicks ticks: UInt64, numer: UInt64, denom: UInt64) -> UInt64 {
        let (high, low) = ticks.multipliedFullWidth(by: numer)
        guard high == 0 else {
            let value = Double(ticks) * Double(numer) / Double(denom)
            return value >= Double(UInt64.max) ? .max : UInt64(value)
        }
        return low / denom
    }
}

/// Basic identity for every process on the Mac (readable for all users via sysctl).
struct RawProcess: Sendable {
    let pid: Int32
    let parentPID: Int32
    let uid: UInt32
    let shortName: String
    let startMicros: UInt64
}

/// Usage counters, readable only for processes the current user may inspect.
struct RawUsage: Sendable {
    let cpuNanoseconds: UInt64
    let footprint: UInt64
    let diskRead: UInt64
    let diskWrite: UInt64
    /// Nanojoules.
    let billedEnergy: UInt64
}

enum ProcessEnumerator {
    static func listAll() -> [RawProcess] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        // Leave headroom: processes may start between the two calls.
        var buffer = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 64)
        size = buffer.count * stride
        guard sysctl(&mib, 4, &buffer, &size, nil, 0) == 0 else { return [] }
        let count = size / stride
        var result: [RawProcess] = []
        result.reserveCapacity(count)
        for index in 0..<count {
            let info = buffer[index]
            let pid = info.kp_proc.p_pid
            guard pid >= 0 else { continue }
            var comm = info.kp_proc.p_comm
            let name = withUnsafeBytes(of: &comm) { raw in
                String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
            }
            let start = info.kp_proc.p_starttime
            let micros = UInt64(max(start.tv_sec, 0)) * 1_000_000 + UInt64(max(start.tv_usec, 0))
            result.append(RawProcess(pid: pid, parentPID: info.kp_eproc.e_ppid,
                                     uid: info.kp_eproc.e_ucred.cr_uid, shortName: name, startMicros: micros))
        }
        return result
    }

    /// Start time of one PID, used to confirm a process is still the same instance before signalling it.
    static func startMicros(of pid: Int32) -> UInt64? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_pid == pid else { return nil }
        let start = info.kp_proc.p_starttime
        return UInt64(max(start.tv_sec, 0)) * 1_000_000 + UInt64(max(start.tv_usec, 0))
    }

    static func path(of pid: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = buffer.withUnsafeMutableBytes { raw in
            proc_pidpath(pid, raw.baseAddress, UInt32(raw.count))
        }
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
    }

    static func usage(of pid: Int32) -> RawUsage? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        guard result == 0 else { return nil }
        let cpuTicks = info.ri_user_time &+ info.ri_system_time
        return RawUsage(
            cpuNanoseconds: MachTime.nanoseconds(fromTicks: cpuTicks),
            footprint: info.ri_phys_footprint,
            diskRead: info.ri_diskio_bytesread,
            diskWrite: info.ri_diskio_byteswritten,
            billedEnergy: info.ri_billed_energy
        )
    }

    static func threadCount(of pid: Int32) -> Int? {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
        return Int(info.pti_threadnum)
    }
}

/// Resolves the "responsible" process macOS attributes work to (e.g. Chrome for its helpers,
/// Terminal for a command started in it). Uses a libsystem symbol looked up at runtime;
/// returns nil if it is unavailable, in which case attribution falls back to bundle paths.
enum ResponsibleProcess {
    private typealias Function = @convention(c) (Int32) -> Int32

    private static let function: Function? = {
        guard let handle = UnsafeMutableRawPointer(bitPattern: -2), // RTLD_DEFAULT
              let symbol = dlsym(handle, "responsibility_get_pid_responsible_for_pid")
        else { return nil }
        return unsafeBitCast(symbol, to: Function.self)
    }()

    static func pid(for pid: Int32) -> Int32? {
        guard let function else { return nil }
        let result = function(pid)
        return result > 0 ? result : nil
    }
}
