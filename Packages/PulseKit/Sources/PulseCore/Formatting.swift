import Foundation

/// One formatting vocabulary for every number Pulse shows.
public enum PulseFormat {
    public static func bytes(_ value: UInt64) -> String {
        Int64(clamping: value).formatted(.byteCount(style: .memory, spellsOutZero: false))
    }

    public static func bytes(_ value: Double) -> String {
        bytes(UInt64(max(value, 0)))
    }

    /// Disk space, rounded for reading: "8.4 GB", "142 GB", "1.2 TB".
    public static func space(_ value: UInt64) -> String {
        for (unit, name) in [(1_099_511_627_776.0, "TB"), (bytesPerGigabyte, "GB")] where Double(value) >= unit {
            let amount = Double(value) / unit
            return amount.formatted(.number.precision(.fractionLength(amount < 100 ? 0...1 : 0...0))) + " " + name
        }
        return bytes(value)
    }

    /// "0%", "3.4%", "12%", "250%".
    public static func percent(_ value: Double) -> String {
        if value <= 0 { return "0%" }
        if value < 0.1 { return "<0.1%" }
        if value < 10 { return value.formatted(.number.precision(.fractionLength(1))) + "%" }
        return Int(value.rounded()).formatted() + "%"
    }

    /// Whole percentages, for the menu bar: steadier to read, and the label redraws less often.
    public static func wholePercent(_ value: Double) -> String {
        "\(Int(max(value, 0).rounded()))%"
    }

    public static func rate(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond < 1 { return "0 KB/s" }
        if bytesPerSecond < 1000 { return "\(Int(bytesPerSecond)) B/s" }
        return Int64(bytesPerSecond).formatted(.byteCount(style: .decimal)) + "/s"
    }

    public static func power(_ watts: Double) -> String {
        let milliwatts = Int((watts * 1000).rounded())
        if milliwatts <= 0 { return "0 W" }
        if watts < 1 { return milliwatts.formatted() + " mW" }
        return watts.formatted(.number.precision(.fractionLength(1))) + " W"
    }

    /// For chart axes: "10 W" rather than "10.0 W".
    public static func powerTick(_ watts: Double) -> String {
        watts > 0 && watts == watts.rounded() ? "\(Int(watts)) W" : power(watts)
    }

    /// Energy in watt-hours: "850 mWh", "12.4 Wh", "1.2 kWh".
    public static func energy(_ wattHours: Double) -> String {
        if wattHours <= 0.0005 { return "0 Wh" }
        if wattHours < 1 { return Int((wattHours * 1000).rounded()).formatted() + " mWh" }
        if wattHours >= 1000 { return (wattHours / 1000).formatted(.number.precision(.fractionLength(1))) + " kWh" }
        return wattHours.formatted(.number.precision(.fractionLength(wattHours < 100 ? 1 : 0))) + " Wh"
    }

    /// Gigabytes for chart axes, so ticks land on round numbers ("4 GB", "8 GB").
    public static let bytesPerGigabyte = 1_073_741_824.0

    public static func gigabytes(_ value: Double) -> String {
        let rounded = value >= 10 || value == value.rounded() ? value.formatted(.number.precision(.fractionLength(0)))
                                                              : value.formatted(.number.precision(.fractionLength(1)))
        return rounded + " GB"
    }

    /// "45s", "12m", "3h 5m", "2d 4h".
    public static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(max(seconds, 0))
        let days = total / 86_400, hours = (total % 86_400) / 3600, minutes = (total % 3600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        if minutes > 0 { return "\(minutes)m" }
        return "\(total)s"
    }

    /// CPU time, e.g. "1h 12m" or "38s".
    public static func cpuTime(_ seconds: TimeInterval) -> String {
        seconds < 1 ? "<1s" : duration(seconds)
    }
}
