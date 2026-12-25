import PulseCore
import PulseDesign
import SwiftUI

/// The Mac Status widget's content. Shared so the app's debug captures can show it.
struct MacStatusView: View {
    let reading: MacReading
    let isWide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: PulseSpacing.small) {
            HStack {
                Text("Mac").font(PulseType.headline)
                Spacer()
                // Widgets aren't live, so say when this was measured.
                Text(reading.date, style: .time).font(PulseType.caption).foregroundStyle(.secondary)
            }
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

    private var cpu: some View {
        meter(.cpu, value: PulseFormat.wholePercent(reading.cpuPercent), fraction: reading.cpuPercent / 100)
    }

    private var memory: some View {
        meter(.memory, value: "\(Int(reading.memory.usedFraction * 100))%", fraction: reading.memory.usedFraction)
    }

    @ViewBuilder private var storage: some View {
        if let disk = reading.disk, disk.total > 0 {
            meter(.disk, value: "\(PulseFormat.gigabytes((Double(disk.free) / PulseFormat.bytesPerGigabyte).rounded())) free", fraction: 1 - Double(disk.free) / Double(disk.total))
        }
    }

    @ViewBuilder private var battery: some View {
        if let battery = reading.battery {
            meter(title: "Battery", symbol: battery.isCharging ? "battery.100percent.bolt" : "battery.75percent",
                  color: MetricKind.energy.color, value: "\(Int((battery.level * 100).rounded()))%", fraction: battery.level)
        } else {
            // Desktop Macs have no battery: show memory pressure instead.
            let level = StatusLevel(pressure: reading.memory.pressure)
            VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                Text("Memory pressure").font(PulseType.caption).foregroundStyle(.secondary)
                Label(reading.memory.pressure.label, systemImage: level.symbol).font(PulseType.detail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func meter(_ kind: MetricKind, value: String, fraction: Double) -> some View {
        meter(title: kind == .disk ? "Storage" : kind.title, symbol: kind.symbol, color: kind.color, value: value, fraction: fraction)
    }

    private func meter(title: String, symbol: String, color: Color, value: String, fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
            HStack(spacing: PulseSpacing.xs) {
                Text(title).font(PulseType.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(value).font(PulseType.caption.weight(.semibold)).monospacedDigit().lineLimit(1)
            }
            UsageBar(fraction: fraction, color: color)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}
