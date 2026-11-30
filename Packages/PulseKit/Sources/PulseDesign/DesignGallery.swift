import PulseCore
import SwiftUI

/// Every component on one screen, for checking consistency in Light/Dark,
/// Reduce Transparency and Increase Contrast. Opened from Help ▸ Design Gallery in debug builds.
public struct DesignGallery: View {
    @State private var selection: Date?

    public init() {}

    private var samplePoints: [TimelinePoint] {
        let start = Date().addingTimeInterval(-3600)
        return (0..<60).compactMap { minute in
            guard !(30..<36).contains(minute) else { return nil } // a gap, as after sleep
            let value = 20 + 15 * sin(Double(minute) / 6) + (minute == 48 ? 55 : 0)
            return TimelinePoint(date: start.addingTimeInterval(TimeInterval(minute * 60)), value: value, peak: value + 8)
        }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.xl) {
                SectionHeader("Metric colours", subtitle: "One colour per metric, everywhere")
                HStack(spacing: PulseSpacing.medium) {
                    ForEach(MetricKind.allCases, id: \.self) { kind in
                        Label(kind.title, systemImage: kind.symbol)
                            .foregroundStyle(kind.color)
                            .font(PulseType.bodyEmphasized)
                    }
                }

                SectionHeader("Status")
                HStack(spacing: PulseSpacing.small) {
                    StatusBadge(.normal)
                    StatusBadge(.elevated)
                    StatusBadge(.critical)
                }

                SectionHeader("Metric tiles")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: PulseLayout.tileMinWidth), spacing: PulseSpacing.medium)],
                          spacing: PulseSpacing.medium) {
                    MetricTile(kind: .cpu, value: "23%", numericValue: 23, detail: "User 15% · System 8%",
                               status: .normal, series: samplePoints.map(\.value), seriesMaximum: 100)
                    MetricTile(kind: .memory, value: "11.2 GB", numericValue: 11.2, detail: "of 16 GB · Swap 0 KB",
                               status: .elevated, series: samplePoints.map { $0.value / 2 + 30 }, seriesMaximum: 100)
                    MetricTile(kind: .network, value: "1.2 MB/s", numericValue: 1.2, detail: "↑ 84 KB/s")
                    MetricTile(kind: .disk, value: "212 GB free", numericValue: 212, detail: "of 994 GB", status: .critical)
                }

                SectionHeader("Gauges and bars")
                HStack(spacing: PulseSpacing.xl) {
                    GaugeRing(fraction: 0.23, color: MetricKind.cpu.color, label: "23%", caption: "CPU")
                        .frame(width: 72, height: 72)
                    GaugeRing(fraction: 0.7, color: MetricKind.memory.color, label: "70%", caption: "Memory")
                        .frame(width: 72, height: 72)
                    VStack(spacing: PulseSpacing.small) {
                        UsageBar(fraction: 0.15, color: MetricKind.cpu.color)
                        UsageBar(fraction: 0.6, color: MetricKind.memory.color)
                        UsageBar(fraction: 0.95, color: MetricKind.energy.color)
                    }
                    .frame(width: 160)
                }

                SectionHeader("Timeline", subtitle: "Gaps are shown honestly; hover to inspect")
                PulseCard {
                    TimelineChart(points: samplePoints, kind: .cpu,
                                  domain: Date().addingTimeInterval(-3600)...Date(), yMaximum: 100,
                                  selection: $selection) { PulseFormat.percent($0) }
                        .frame(height: 160)
                }

                SectionHeader("Floating glass controls", subtitle: "Glass only on the control layer")
                HStack(spacing: PulseSpacing.small) {
                    Button("Quit", systemImage: "xmark.circle") {}
                    Button("Force Quit", systemImage: "exclamationmark.octagon", role: .destructive) {}
                }
                .padding(.horizontal, PulseSpacing.medium)
                .padding(.vertical, PulseSpacing.small)
                .pulseGlass(in: Capsule())

                SectionHeader("Empty state")
                PulseEmptyState("No history yet", symbol: "clock",
                                message: "Pulse records usage while it runs. Check back in a few minutes.")
                    .frame(height: 180)
            }
            .padding(PulseSpacing.xl)
        }
        .frame(minWidth: 720, minHeight: 600)
    }
}
