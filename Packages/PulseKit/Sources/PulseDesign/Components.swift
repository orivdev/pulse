import Charts
import PulseCore
import SwiftUI

// MARK: Surfaces

/// Content-layer card: solid, never glass. Glass is reserved for navigation and floating controls.
public struct PulseCard<Content: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    private let padding: CGFloat
    private let content: Content

    public init(padding: CGFloat = PulseSpacing.large, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: PulseRadius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: PulseRadius.card, style: .continuous)
                    .strokeBorder(.separator, lineWidth: contrast == .increased ? PulseOutline.enhanced : PulseOutline.hairline)
            }
            // VoiceOver reads one card to its end before the card beside it, not row by row across both.
            .accessibilityElement(children: .contain)
    }
}

/// Liquid Glass for floating controls, with a solid fallback under Reduce Transparency
/// and Increase Contrast (matching how system controls behave).
public struct PulseGlass<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let shape: S
    let interactive: Bool

    public func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content
                .background(Color(nsColor: .windowBackgroundColor), in: shape)
                .overlay { shape.strokeBorder(.separator, lineWidth: PulseOutline.enhanced) }
        } else {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        }
    }
}

extension View {
    public func pulseGlass<S: InsettableShape>(in shape: S, interactive: Bool = true) -> some View {
        modifier(PulseGlass(shape: shape, interactive: interactive))
    }
}

// MARK: Layout

extension View {
    /// Sets `isNarrow` when this view's width crosses `width`. Only the crossing updates state, so
    /// resizing a window doesn't redraw its content for every point.
    public func isNarrower(than width: CGFloat, _ isNarrow: Binding<Bool>) -> some View {
        onGeometryChange(for: Bool.self) { $0.size.width < width } action: { isNarrow.wrappedValue = $0 }
    }
}

// MARK: Text

public struct SectionHeader<Trailing: View>: View {
    let title: String
    let subtitle: String?
    let trailing: Trailing

    public init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: PulseSpacing.small) {
            VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                Text(title).font(PulseType.title)
                if let subtitle {
                    Text(subtitle).font(PulseType.detail).foregroundStyle(.secondary)
                }
            }
            // Only the text is the heading, so VoiceOver can still reach a control beside it.
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: PulseSpacing.small)
            trailing
        }
    }
}

/// A large live number. It isn't animated: live values change every few seconds, and each
/// change should cost one frame.
public struct MetricValue: View {
    let text: String
    let font: Font

    public init(_ text: String, font: Font = PulseType.metricLarge) {
        self.text = text
        self.font = font
    }

    public var body: some View {
        Text(text)
            .font(font)
            .lineLimit(1)
    }
}

public struct StatusBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    let level: StatusLevel
    let text: String?

    public init(_ level: StatusLevel, text: String? = nil) {
        self.level = level
        self.text = text
    }

    public var body: some View {
        Label(text ?? level.label, systemImage: level.symbol)
            .font(PulseType.badge)
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(level.color)
            .padding(.horizontal, PulseSpacing.small - 2)
            .padding(.vertical, PulseSpacing.xxs + 1)
            .background(level.color.opacity(colorScheme == .dark ? 0.14 : 0.12), in: Capsule())
            .overlay {
                if contrast == .increased {
                    Capsule().strokeBorder(level.color.opacity(0.65), lineWidth: PulseOutline.enhanced)
                }
            }
            .accessibilityLabel("Status: \(text ?? level.label)")
    }
}

/// Inline tinted banner for attention items, deliberate monitoring pauses, and macOS-initiated pauses.
public struct NoticeBanner<Actions: View>: View {
    public enum Tone: Sendable, Hashable {
        case calm, elevated, critical

        var color: Color {
            switch self {
            case .calm: PulseColor.brand
            case .elevated: StatusLevel.elevated.color
            case .critical: StatusLevel.critical.color
            }
        }

        var defaultSymbol: String {
            switch self {
            case .calm: "pause.circle.fill"
            case .elevated: StatusLevel.elevated.symbol
            case .critical: StatusLevel.critical.symbol
            }
        }
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    let tone: Tone
    let symbol: String
    let title: String
    let detail: String
    let actions: Actions

    public init(tone: Tone, symbol: String? = nil, title: String, detail: String,
                @ViewBuilder actions: () -> Actions) {
        self.tone = tone
        self.symbol = symbol ?? tone.defaultSymbol
        self.title = title
        self.detail = detail
        self.actions = actions()
    }

    public var body: some View {
        HStack(alignment: .center, spacing: PulseSpacing.small + 2) {
            Image(systemName: symbol)
                .font(.system(size: 16))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tone.color)
            VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                Text(title).font(PulseType.bodyEmphasized)
                Text(detail)
                    .font(PulseType.detail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: PulseSpacing.small)
            actions
        }
        .padding(.horizontal, PulseSpacing.medium + 2)
        .padding(.vertical, PulseSpacing.medium)
        .background(tone.color.opacity(colorScheme == .dark ? 0.14 : 0.11),
                    in: RoundedRectangle(cornerRadius: PulseRadius.panel, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: PulseRadius.panel, style: .continuous)
                .strokeBorder(tone.color.opacity(contrast == .increased ? 0.6 : 0.2),
                              lineWidth: contrast == .increased ? PulseOutline.enhanced : PulseOutline.hairline)
        }
        .accessibilityElement(children: .contain)
    }
}

extension NoticeBanner where Actions == EmptyView {
    public init(tone: Tone, symbol: String? = nil, title: String, detail: String) {
        self.init(tone: tone, symbol: symbol, title: title, detail: detail) { EmptyView() }
    }
}

/// Compact framed KPI tile for Power and History summary strips.
public struct SummaryMetricTile: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let title: String
    let value: String
    let subtitle: String?
    let emphasized: Bool

    public init(_ title: String, value: String, subtitle: String? = nil, emphasized: Bool = false) {
        self.title = title
        self.value = value
        self.subtitle = subtitle
        self.emphasized = emphasized
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PulseSpacing.xxs + 1) {
            Text(title)
                .font(PulseType.sectionLabel)
                .foregroundStyle(emphasized ? PulseColor.brand : .secondary)
                .lineLimit(1)
            Text(value)
                .font(PulseType.metricMedium)
                .lineLimit(1)
            if let subtitle {
                Text(subtitle)
                    .font(PulseType.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, PulseSpacing.medium + 2)
        .padding(.vertical, PulseSpacing.small + 2)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: PulseRadius.panel, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: PulseRadius.panel, style: .continuous)
                .strokeBorder(emphasized ? PulseColor.brand.opacity(0.35) : Color(nsColor: .separatorColor),
                              lineWidth: contrast == .increased ? PulseOutline.enhanced : PulseOutline.hairline)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Data display

/// A thin inline bar for table cells (e.g. CPU share).
public struct UsageBar: View {
    let fraction: Double
    let color: Color
    let height: CGFloat

    public init(fraction: Double, color: Color, height: CGFloat = 4) {
        self.fraction = fraction
        self.color = color
        self.height = height
    }

    // No GeometryReader: this appears in every table row, so it must lay out in one pass.
    public var body: some View {
        let clamped = min(max(fraction, 0), 1)
        Capsule()
            .fill(.quaternary)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(color)
                    .scaleEffect(x: clamped > 0 ? max(clamped, 0.02) : 0, y: 1, anchor: .leading)
            }
            .clipShape(Capsule())
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

public struct GaugeRing: View {
    let fraction: Double
    let color: Color
    let lineWidth: CGFloat
    let label: String
    let caption: String?

    public init(fraction: Double, color: Color, lineWidth: CGFloat = 7, label: String, caption: String? = nil) {
        self.fraction = fraction
        self.color = color
        self.lineWidth = lineWidth
        self.label = label
        self.caption = caption
    }

    public var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            // Live values change every few seconds; they aren't animated, so each update is one frame.
            VStack(spacing: 0) {
                Text(label)
                    .font(PulseType.metricMedium)
                if let caption {
                    Text(caption).font(PulseType.badge).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption ?? "")
        .accessibilityValue(label)
    }
}

public struct Sparkline: View {
    let values: [Double]
    let color: Color
    let maximum: Double?

    /// - Parameter maximum: the top of the scale. Defaults to the largest value.
    public init(values: [Double], color: Color, maximum: Double? = nil) {
        self.values = values
        self.color = color
        self.maximum = maximum
    }

    /// A scale that keeps low values readable: at least `floor`, with headroom above the peak,
    /// never above `ceiling` (for example 30...100 for CPU percent).
    public static func scale(for values: [Double], floor: Double, ceiling: Double) -> Double {
        min(max(floor, (values.max() ?? 0) * 1.25), ceiling)
    }

    // Drawn as two shapes rather than a Swift Charts chart: sparklines update on every sample in
    // several places at once, and a path costs a fraction of a chart's layout.
    public var body: some View {
        let top = max(maximum ?? (values.max() ?? 1), 0.0001)
        ZStack(alignment: .bottom) {
            // One reading isn't a trend: show an empty track rather than a flat line.
            if values.count < 2 {
                Capsule().fill(.quaternary).frame(height: 2)
            } else {
                SparklineShape(values: values, maximum: top, closed: true)
                    .fill(LinearGradient(colors: [color.opacity(0.28), color.opacity(0.02)],
                                         startPoint: .top, endPoint: .bottom))
                SparklineShape(values: values, maximum: top, closed: false)
                    .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// The line (or filled area) of a sparkline, scaled to fill its frame.
struct SparklineShape: Shape {
    let values: [Double]
    let maximum: Double
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard !values.isEmpty else { return path }
        let inset: CGFloat = closed ? 0 : 0.75 // keep the stroke inside the frame
        let height = rect.height - inset * 2
        let step = values.count > 1 ? rect.width / CGFloat(values.count - 1) : 0
        func point(_ index: Int) -> CGPoint {
            let fraction = min(max(values[index] / maximum, 0), 1)
            return CGPoint(x: rect.minX + CGFloat(index) * step,
                           y: rect.maxY - inset - CGFloat(fraction) * height)
        }
        if closed { path.move(to: CGPoint(x: rect.minX, y: rect.maxY)); path.addLine(to: point(0)) }
        else { path.move(to: point(0)) }
        for index in values.indices.dropFirst() { path.addLine(to: point(index)) }
        if values.count == 1 { path.addLine(to: CGPoint(x: rect.maxX, y: point(0).y)) }
        if closed {
            path.addLine(to: CGPoint(x: values.count == 1 ? rect.maxX : point(values.count - 1).x, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

/// The overview tile: metric name, big value, detail, and a footer visual (sparkline or bar).
/// A status badge appears only when the metric is not normal, so a healthy Mac looks calm.
public struct MetricTile<Footer: View>: View {
    let kind: MetricKind
    let value: String
    let detail: String
    let status: StatusLevel?
    let statusText: String?
    let footer: Footer

    public init(kind: MetricKind, value: String, detail: String, status: StatusLevel? = nil,
                statusText: String? = nil, @ViewBuilder footer: () -> Footer) {
        self.kind = kind
        self.value = value
        self.detail = detail
        self.status = status
        self.statusText = statusText
        self.footer = footer()
    }

    public var body: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: PulseSpacing.small) {
                HStack(spacing: PulseSpacing.xs) {
                    Image(systemName: kind.symbol)
                        .foregroundStyle(kind.color)
                        .font(PulseType.detail.weight(.semibold))
                    Text(kind.title).font(PulseType.sectionLabel).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if let status, status != .normal { StatusBadge(status, text: statusText) }
                }
                // The badge is taller than the text; a fixed height keeps the tiles in a row aligned.
                .frame(height: 18)
                MetricValue(value)
                Text(detail)
                    .font(PulseType.detail)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                footer
                    .frame(height: PulseLayout.tileFooterHeight, alignment: .bottom)
                    .frame(maxWidth: .infinity)
            }
        }
        .help(kind.explanation)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.title)
        .accessibilityValue("\(value). \(detail)\(status.map { ". Status \(statusText ?? $0.label)" } ?? "")")
        .accessibilityHint(kind.explanation)
    }
}

extension MetricTile where Footer == Sparkline {
    /// A tile with a sparkline footer.
    public init(kind: MetricKind, value: String, detail: String, status: StatusLevel? = nil,
                series: [Double], seriesMaximum: Double? = nil) {
        self.init(kind: kind, value: value, detail: detail, status: status) {
            Sparkline(values: series, color: kind.color, maximum: seriesMaximum)
        }
    }
}

// MARK: Charts

public struct TimelinePoint: Identifiable, Hashable, Sendable {
    public var id: Date { date }
    public let date: Date
    public let value: Double
    public let peak: Double?

    public init(date: Date, value: Double, peak: Double? = nil) {
        self.date = date
        self.value = value
        self.peak = peak
    }
}

/// History chart with honest gaps (sleep, Pulse not running) and hover/click selection.
///
/// Segments and gaps are worked out once when the chart is created, not on every hover frame.
/// Unrecorded stretches are shaded so "no data" never looks like "zero".
public struct TimelineChart: View {
    let kind: MetricKind
    let domain: ClosedRange<Date>
    let yMaximum: Double
    let yAxisValues: [Double]?
    let format: (Double) -> String
    let axisFormat: (Double) -> String
    @Binding var selection: Date?
    private let segmented: [(index: Int, point: TimelinePoint)]
    private let gaps: [ClosedRange<Date>]
    private let points: [TimelinePoint]

    public init(points: [TimelinePoint], kind: MetricKind, domain: ClosedRange<Date>, yMaximum: Double? = nil,
                yAxisValues: [Double]? = nil,
                selection: Binding<Date?> = .constant(nil), axisFormat: ((Double) -> String)? = nil,
                format: @escaping (Double) -> String) {
        self.points = points
        self.kind = kind
        self.domain = domain
        self.yAxisValues = yAxisValues
        self.format = format
        self.axisFormat = axisFormat ?? format
        self.yMaximum = max(yMaximum ?? (points.map(\.value).max() ?? 1) * 1.15, 0.0001)
        _selection = selection
        (segmented, gaps) = Self.analyse(points, domain: domain)
    }

    /// Splits points wherever consecutive samples are much further apart than usual, and lists the
    /// unrecorded stretches (including before the first and after the last sample).
    static func analyse(_ points: [TimelinePoint], domain: ClosedRange<Date>)
        -> ([(index: Int, point: TimelinePoint)], [ClosedRange<Date>]) {
        guard let first = points.first, let last = points.last else { return ([], [domain]) }
        var typical: TimeInterval = 60
        if points.count > 1 {
            let steps = zip(points, points.dropFirst()).map { $1.date.timeIntervalSince($0.date) }.sorted()
            typical = max(steps[steps.count / 2], 1)
        }
        var segment = 0
        var result: [(index: Int, point: TimelinePoint)] = [(0, first)]
        var gaps: [ClosedRange<Date>] = []
        if first.date.timeIntervalSince(domain.lowerBound) > typical * 3 { gaps.append(domain.lowerBound...first.date) }
        for (previous, point) in zip(points, points.dropFirst()) {
            if point.date.timeIntervalSince(previous.date) > typical * 3 {
                segment += 1
                gaps.append(previous.date...point.date)
            }
            result.append((segment, point))
        }
        if domain.upperBound.timeIntervalSince(last.date) > typical * 3 { gaps.append(last.date...domain.upperBound) }
        return (result, gaps)
    }

    /// Ranges over a day need the day in the label, not just the time.
    private var isLong: Bool { domain.upperBound.timeIntervalSince(domain.lowerBound) > 26 * 3600 }

    private var selectedPoint: TimelinePoint? {
        guard let selection else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selection)) < abs($1.date.timeIntervalSince(selection)) }
    }

    public var body: some View {
        Chart {
            ForEach(Array(gaps.enumerated()), id: \.offset) { _, gap in
                RectangleMark(xStart: .value("From", gap.lowerBound), xEnd: .value("To", gap.upperBound),
                              yStart: .value("Bottom", 0), yEnd: .value("Top", yMaximum))
                    .foregroundStyle(.quaternary.opacity(0.35))
            }
            ForEach(segmented, id: \.point.date) { item in
                AreaMark(x: .value("Time", item.point.date), y: .value(kind.title, item.point.value),
                         series: .value("Segment", item.index))
                    .foregroundStyle(LinearGradient(colors: [kind.color.opacity(0.25), kind.color.opacity(0.02)],
                                                    startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Time", item.point.date), y: .value(kind.title, item.point.value),
                         series: .value("Segment", item.index))
                    .foregroundStyle(kind.color)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .interpolationMethod(.monotone)
            }
            if let point = selectedPoint {
                RuleMark(x: .value("Selected", point.date))
                    .foregroundStyle(.secondary.opacity(0.5))
                    .annotation(position: .top, spacing: 0,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(point.date, format: isLong ? .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()
                                                        : .dateTime.hour().minute())
                                .font(PulseType.badge).foregroundStyle(.secondary)
                            Text(format(point.value)).font(PulseType.headline.monospacedDigit())
                            if let peak = point.peak, peak > point.value {
                                Text("Peak \(format(peak))").font(PulseType.badge).foregroundStyle(.secondary)
                            }
                        }
                        .padding(PulseSpacing.small)
                        .background(.background, in: RoundedRectangle(cornerRadius: PulseRadius.control))
                        .overlay { RoundedRectangle(cornerRadius: PulseRadius.control).strokeBorder(.separator) }
                    }
                PointMark(x: .value("Selected", point.date), y: .value(kind.title, point.value))
                    .foregroundStyle(kind.color)
            }
        }
        .chartXScale(domain: domain)
        .chartXAxis {
            // Times only (no dates) so labels never truncate; long ranges show hours.
            let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
            AxisMarks(values: .automatic(desiredCount: span > 3 * 86_400 ? 5 : 4)) { value in
                AxisGridLine()
                AxisTick()
                // A label right at the trailing edge has no room and would be cut off.
                let nearEnd = value.as(Date.self).map { domain.upperBound.timeIntervalSince($0) < span * 0.07 } ?? false
                if nearEnd {
                    AxisValueLabel("")
                } else if span > 3 * 86_400 {
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                } else if span > 6 * 3600 {
                    AxisValueLabel(format: .dateTime.hour())
                } else {
                    AxisValueLabel(format: .dateTime.hour().minute())
                }
            }
        }
        .chartYScale(domain: 0...yMaximum)
        .chartYAxis {
            if let yAxisValues {
                AxisMarks(position: .leading, values: yAxisValues) { value in
                    AxisGridLine()
                    AxisValueLabel { if let number = value.as(Double.self) { Text(axisFormat(number)) } }
                }
            } else {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine()
                    AxisValueLabel { if let number = value.as(Double.self) { Text(axisFormat(number)) } }
                }
            }
        }
        .chartXSelection(value: $selection)
        .accessibilityLabel("\(kind.title) over time")
    }
}

/// Explains the shaded stretches of a `TimelineChart`. Sits in the chart's header, clear of the data.
public struct GapLegend: View {
    public init() {}

    public var body: some View {
        HStack(spacing: PulseSpacing.xs) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(.quaternary)
                .strokeBorder(.separator, lineWidth: PulseOutline.hairline)
                .frame(width: 9, height: 9)
            Text("Not recorded").font(PulseType.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .fixedSize()
        .help("Your Mac was asleep, or Pulse wasn't running or was paused.")
    }
}

// MARK: Empty state

public struct PulseEmptyState<Actions: View>: View {
    let title: String
    let symbol: String
    let message: String
    let actions: Actions

    public init(_ title: String, symbol: String, message: String,
                @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.symbol = symbol
        self.message = message
        self.actions = actions()
    }

    public var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            actions
        }
    }
}

extension PulseEmptyState where Actions == EmptyView {
    public init(_ title: String, symbol: String, message: String) {
        self.init(title, symbol: symbol, message: message) { EmptyView() }
    }
}
