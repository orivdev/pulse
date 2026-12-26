import PulseCore
import PulseDesign
import SwiftUI

/// The Mac Status widget's content. Shared so the app's debug captures can show it.
struct MacStatusView: View {
    let reading: MacReading
    let isWide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: PulseSpacing.small) {
            HStack(spacing: PulseSpacing.xs) {
                Image("MenuBarIcon").foregroundStyle(PulseColor.brand).accessibilityHidden(true)
                Text("Mac").font(PulseType.headline)
                if isWide { status.padding(.leading, PulseSpacing.xs) }
                Spacer(minLength: 0)
                // Widgets aren't live, so say when this was measured.
                Text(reading.date, style: .time).font(PulseType.caption).foregroundStyle(.secondary)
            }
            if !isWide { status }
            Spacer(minLength: 0)
            if isWide {
                Grid(horizontalSpacing: PulseSpacing.xl, verticalSpacing: PulseSpacing.medium) {
                    GridRow { cpu; memory }
                    GridRow {
                        storage
                        battery
                    }
                }
            } else {
                cpu
                memory
                storage
            }
        }
    }

    /// The most serious lasting problem. CPU isn't judged: this is a one-second reading shown for 15 minutes.
    private var status: some View {
        let disk = reading.disk.map { StatusLevel(diskFreeFraction: $0.freeFraction) } ?? .normal
        let memory = StatusLevel(pressure: reading.memory.pressure)
        let level = max(disk, memory)
        let text = level == .normal ? "All good"
            : memory == level ? "Memory \(reading.memory.pressure.label.lowercased())"
            : level == .critical ? "Disk almost full" : "Low storage"
        return Label(text, systemImage: level.symbol)
            .font(PulseType.caption.weight(level == .normal ? .regular : .semibold))
            .foregroundStyle(level == .normal ? AnyShapeStyle(.secondary) : AnyShapeStyle(level.color))
            .lineLimit(1)
    }

    private var cpu: some View {
        meter(.cpu, value: PulseFormat.wholePercent(reading.cpuPercent), fraction: reading.cpuPercent / 100)
    }

    private var memory: some View {
        meter(.memory, value: "\(Int(reading.memory.usedFraction * 100))%", fraction: reading.memory.usedFraction)
    }

    @ViewBuilder private var storage: some View {
        if let disk = reading.disk, disk.total > 0 {
            let free = PulseFormat.space(disk.free)
            meter(title: isWide ? "Storage" : "Free", color: MetricKind.disk.color, value: isWide ? "\(free) free" : free,
                  fraction: 1 - disk.freeFraction)
        }
    }

    @ViewBuilder private var battery: some View {
        if let battery = reading.battery {
            meter(title: battery.isCharging ? "Charging" : "Battery", color: MetricKind.energy.color, value: "\(Int((battery.level * 100).rounded()))%", fraction: battery.level)
        } else {
            // Desktop Macs have no battery: show memory pressure instead.
            let level = StatusLevel(pressure: reading.memory.pressure)
            meter(title: "Pressure", color: level.color, value: reading.memory.pressure.label,
                  fraction: level == .normal ? 0.25 : level == .elevated ? 0.6 : 1)
        }
    }

    private func meter(_ kind: MetricKind, value: String, fraction: Double) -> some View {
        meter(title: kind.title, color: kind.color, value: value, fraction: fraction)
    }

    private func meter(title: String, color: Color, value: String, fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: PulseSpacing.xs) {
                Text(title).font(PulseType.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(value).font(isWide ? PulseType.metricMedium : PulseType.caption.weight(.semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            UsageBar(fraction: fraction, color: color, height: 5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}
