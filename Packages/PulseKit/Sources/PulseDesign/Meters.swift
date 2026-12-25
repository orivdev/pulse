import PulseCore
import SwiftUI

// MARK: Segmented bar

/// One part of a `SegmentedBar`.
public struct BarSegment: Identifiable, Sendable {
    public let id: String
    public let value: Double
    public let color: Color

    public init(_ id: String, value: Double, color: Color) {
        self.id = id
        self.value = value
        self.color = color
    }
}

/// A horizontal bar split into proportional parts, with the unused remainder as track.
/// Laid out in one pass by `ProportionalLayout` (no GeometryReader).
public struct SegmentedBar: View {
    let segments: [BarSegment]
    let total: Double
    let height: CGFloat

    public init(segments: [BarSegment], total: Double, height: CGFloat = 8) {
        self.segments = segments
        self.total = total
        self.height = height
    }

    public var body: some View {
        let used = segments.reduce(0) { $0 + max($1.value, 0) }
        ProportionalLayout(spacing: 1) {
            ForEach(segments) { segment in
                Rectangle().fill(segment.color).layoutValue(key: SegmentWeight.self, value: max(segment.value, 0))
            }
            Color.clear.layoutValue(key: SegmentWeight.self, value: max(total - used, 0))
        }
        .frame(height: height)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: min(height / 2, PulseRadius.badge), style: .continuous))
        .accessibilityHidden(true)
    }
}

struct SegmentWeight: LayoutValueKey {
    static let defaultValue: Double = 0
}

/// Places children side by side with widths proportional to their `SegmentWeight`.
/// Children with no weight take no space.
struct ProportionalLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = proposal.height
            ?? subviews.map { $0.sizeThatFits(ProposedViewSize(width: nil, height: nil)).height }.max() ?? 8
        return CGSize(width: proposal.width ?? 120, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let weighted = subviews.filter { $0[SegmentWeight.self] > 0 }
        let total = weighted.reduce(0) { $0 + $1[SegmentWeight.self] }
        guard total > 0 else { return }
        let available = max(bounds.width - spacing * CGFloat(weighted.count - 1), 0)
        var x = bounds.minX
        for subview in subviews {
            let weight = subview[SegmentWeight.self]
            let width = weight > 0 ? available * weight / total : 0
            subview.place(at: CGPoint(x: x, y: bounds.minY),
                          proposal: ProposedViewSize(width: width, height: bounds.height))
            if weight > 0 { x += width + spacing }
        }
    }
}

// MARK: Memory

/// App, wired, compressed and cached memory as one bar, optionally with a legend.
public struct MemoryCompositionBar: View {
    let memory: MemoryStats
    let showsLegend: Bool
    let height: CGFloat

    public init(memory: MemoryStats, showsLegend: Bool = false, height: CGFloat = 8) {
        self.memory = memory
        self.showsLegend = showsLegend
        self.height = height
    }

    private var parts: [(BarSegment, String)] {
        [
            (BarSegment("App", value: Double(memory.app), color: PulseColor.memoryApp), "App"),
            (BarSegment("Wired", value: Double(memory.wired), color: PulseColor.memoryWired), "Wired"),
            (BarSegment("Compressed", value: Double(memory.compressed), color: PulseColor.memoryCompressed), "Compressed"),
            (BarSegment("Cached", value: Double(memory.cached), color: PulseColor.memoryCached), "Cached files"),
        ]
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PulseSpacing.small) {
            SegmentedBar(segments: parts.map(\.0), total: Double(max(memory.total, 1)), height: height)
            if showsLegend {
                // Swap moves to its own line when the row is too narrow, such as in the smallest window.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PulseSpacing.medium) { legend; Spacer(minLength: 0); swap }
                    VStack(alignment: .leading, spacing: PulseSpacing.xs) {
                        HStack(spacing: PulseSpacing.medium) { legend }
                        swap
                    }
                }
            }
        }
        .accessibilityElement(children: showsLegend ? .contain : .ignore)
        .accessibilityLabel("Memory breakdown")
        .accessibilityValue(parts.map { "\($0.1) \(PulseFormat.bytes($0.0.value))" }.joined(separator: ", "))
    }

    private var legend: some View {
        ForEach(parts, id: \.0.id) { segment, title in
            HStack(spacing: PulseSpacing.xs) {
                Circle().fill(segment.color).frame(width: 8, height: 8)
                Text("\(title) \(PulseFormat.bytes(segment.value))").font(PulseType.caption).monospacedDigit().lineLimit(1)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var swap: some View {
        Text("Swap \(PulseFormat.bytes(memory.swapUsed))").font(PulseType.caption).foregroundStyle(.secondary).lineLimit(1)
    }
}

// MARK: CPU cores

/// Per-core load, grouped into efficiency and performance clusters. Bars stretch to the
/// available width and update without animation.
public struct CoreClusterView: View {
    let cpu: CPUStats
    let height: CGFloat

    public init(cpu: CPUStats, height: CGFloat = 30) {
        self.cpu = cpu
        self.height = height
    }

    public var body: some View {
        if !cpu.cores.isEmpty {
            let split = min(cpu.efficiencyCoreCount, cpu.cores.count)
            let clusters: [(String, String, ArraySlice<Double>, Int)] = split > 0
                ? [("Efficiency", "E", cpu.cores[..<split], 0), ("Performance", "P", cpu.cores[split...], split)]
                : [("Cores", "", cpu.cores[...], 0)]
            // Each cluster's width is proportional to its core count, so every bar is the same width.
            ProportionalLayout(spacing: PulseSpacing.large) {
                ForEach(clusters, id: \.0) { title, short, loads, offset in
                    VStack(alignment: .leading, spacing: PulseSpacing.xs) {
                        HStack(alignment: .bottom, spacing: 3) {
                            ForEach(Array(loads.enumerated()), id: \.offset) { index, load in
                                CoreBar(load: load, color: MetricKind.cpu.color.opacity(short == "E" ? 0.6 : 1))
                                    .frame(height: height)
                                    .help("\(title) core \(offset + index + 1): \(PulseFormat.percent(load))")
                            }
                        }
                        Text(short.isEmpty ? "\(loads.count) cores" : "\(title) · \(loads.count)")
                            .font(PulseType.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutValue(key: SegmentWeight.self, value: Double(loads.count))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("CPU cores")
            .accessibilityValue(cpu.cores.map { PulseFormat.percent($0) }.joined(separator: ", "))
        }
    }
}

private struct CoreBar: View {
    let load: Double
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(.quaternary)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(color)
                    .scaleEffect(x: 1, y: load > 0 ? max(min(load / 100, 1), 0.04) : 0, anchor: .bottom)
            }
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            .frame(minWidth: 3, maxWidth: .infinity)
    }
}
