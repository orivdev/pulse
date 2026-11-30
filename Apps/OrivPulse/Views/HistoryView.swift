import PulseCore
import PulseDesign
import PulseStore
import SwiftUI
import UniformTypeIdentifiers

/// The last 24 hours: system charts, "what caused this spike?", top apps and past alerts.
struct HistoryView: View {
    enum Range: Int, CaseIterable, Identifiable {
        case hour = 1, sixHours = 6, day = 24
        var id: Int { rawValue }
        var title: String { rawValue == 24 ? "24 Hours" : rawValue == 1 ? "1 Hour" : "\(rawValue) Hours" }
        var interval: DateInterval {
            let now = Date()
            return DateInterval(start: now.addingTimeInterval(-TimeInterval(rawValue) * 3600), end: now)
        }
    }

    @Environment(PulseModel.self) private var model
    @State private var range: Range = .day
    @State private var system: [SystemPoint] = []
    @State private var topApps: [AppUsageSummary] = []
    @State private var events: [StoredEvent] = []
    @State private var selection: Date?
    @State private var spikeApps: [AppUsageSummary] = []
    @State private var loaded = false
    @State private var exportDocument: CSVDocument?

    var body: some View {
        let interval = range.interval
        ScrollView {
            VStack(alignment: .leading, spacing: PulseSpacing.xl) {
                if loaded && system.isEmpty {
                    PulseEmptyState("No History Yet", symbol: "clock",
                                    message: model.settings.recordHistory
                                        ? "Pulse records a summary every minute while it runs. Check back in a few minutes."
                                        : "Recording history is turned off in Settings ▸ Privacy.")
                        .frame(height: 320)
                } else {
                    PulseCard {
                        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                            SectionHeader("CPU", subtitle: "Average each minute. Click a moment to see which apps were responsible.")
                            TimelineChart(points: system.map { TimelinePoint(date: $0.date, value: $0.cpuAverage, peak: $0.cpuMax) },
                                          kind: .cpu, domain: interval.start...interval.end, yMaximum: 100,
                                          selection: $selection) { PulseFormat.percent($0) }
                                .frame(height: 170)
                        }
                    }
                    PulseCard {
                        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                            SectionHeader("Memory used", subtitle: memorySubtitle)
                            TimelineChart(points: system.map { TimelinePoint(date: $0.date, value: $0.memoryUsed / PulseFormat.bytesPerGigabyte) },
                                          kind: .memory, domain: interval.start...interval.end,
                                          yMaximum: (system.map(\.memoryTotal).max() ?? 0) / PulseFormat.bytesPerGigabyte,
                                          selection: $selection) { PulseFormat.gigabytes($0) }
                                .frame(height: 150)
                        }
                    }
                    if let selection {
                        SpikeCard(date: selection, apps: spikeApps) { self.selection = nil }
                    }
                    PulseCard {
                        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                            SectionHeader("Top apps", subtitle: "Ranked by total CPU time in the last \(range.title.lowercased())")
                            UsageTable(rows: topApps)
                        }
                    }
                    if !events.isEmpty {
                        PulseCard {
                            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                                SectionHeader("Alerts")
                                ForEach(events) { event in
                                    HStack(alignment: .firstTextBaseline) {
                                        Image(systemName: StatusLevel.elevated.symbol).foregroundStyle(StatusLevel.elevated.color)
                                        VStack(alignment: .leading, spacing: 0) {
                                            Text(event.title).font(PulseType.bodyEmphasized)
                                            Text(event.message).font(PulseType.detail).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(event.date, format: .dateTime.hour().minute())
                                            .font(PulseType.detail).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(PulseSpacing.xl)
            .frame(maxWidth: PulseLayout.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("History")
        .navigationSubtitle("Stored only on this Mac")
        .toolbar {
            ToolbarItem {
                Picker("Range", selection: $range) {
                    ForEach(Range.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            ToolbarItem {
                Button("Export CSV…", systemImage: "square.and.arrow.up") {
                    Task {
                        if let csv = try? await model.store?.exportCSV(range.interval) {
                            exportDocument = CSVDocument(text: csv)
                        }
                    }
                }
                .disabled(system.isEmpty)
                .help("Export per-app minute data as CSV")
            }
        }
        .fileExporter(isPresented: Binding(get: { exportDocument != nil }, set: { if !$0 { exportDocument = nil } }),
                      document: exportDocument, contentType: .commaSeparatedText,
                      defaultFilename: "Oriv Pulse History \(Date().formatted(.iso8601.year().month().day())).csv") { _ in }
        .task(id: "\(range.rawValue)-\(model.historyRevision)") { await load() }
        .task(id: selection) { await loadSpike() }
    }

    private var memorySubtitle: String {
        guard let total = system.last?.memoryTotal, total > 0 else { return "Average each minute" }
        let peak = system.map(\.memoryUsed).max() ?? 0
        return "Peak \(PulseFormat.bytes(peak)) of \(PulseFormat.bytes(total))"
    }

    private func load() async {
        guard let store = model.store else { loaded = true; return }
        let interval = range.interval
        system = (try? await store.systemSeries(interval)) ?? []
        topApps = (try? await store.topApps(interval, limit: 25)) ?? []
        events = (try? await store.events(interval)) ?? []
        loaded = true
    }

    private func loadSpike() async {
        guard let selection, let store = model.store else { spikeApps = []; return }
        spikeApps = (try? await store.appsAt(selection)) ?? []
    }
}

/// "What caused this?": the apps using the most CPU in the selected minute.
private struct SpikeCard: View {
    let date: Date
    let apps: [AppUsageSummary]
    let onClose: () -> Void

    var body: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                SectionHeader("At \(date.formatted(date: .omitted, time: .shortened))", subtitle: "Apps using the most CPU in that minute") {
                    Button("Close", systemImage: "xmark") { onClose() }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                }
                if apps.isEmpty {
                    Text("No app activity was recorded in this minute.").font(PulseType.detail).foregroundStyle(.secondary)
                } else {
                    ForEach(apps) { app in
                        HStack(spacing: PulseSpacing.small) {
                            HistoryAppIcon(bundlePath: app.bundlePath, kind: app.kind)
                            Text(app.name).lineLimit(1)
                            Spacer()
                            Text("avg \(PulseFormat.percent(app.cpuSeconds / 60 * 100)) · peak \(PulseFormat.percent(app.cpuMax))")
                                .font(PulseType.metricInline).foregroundStyle(.secondary)
                            Text(PulseFormat.bytes(app.memoryAverage)).font(PulseType.metricInline)
                                .foregroundStyle(.secondary).frame(width: 72, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }
}

private struct UsageTable: View {
    let rows: [AppUsageSummary]

    var body: some View {
        if rows.isEmpty {
            Text("No app usage recorded yet.").font(PulseType.detail).foregroundStyle(.secondary)
        } else {
            Grid(alignment: .leading, horizontalSpacing: PulseSpacing.large, verticalSpacing: PulseSpacing.small) {
                GridRow {
                    Text("App")
                    Text("CPU time").gridColumnAlignment(.trailing)
                    Text("Avg CPU").gridColumnAlignment(.trailing)
                    Text("Peak CPU").gridColumnAlignment(.trailing)
                    Text("Avg memory").gridColumnAlignment(.trailing)
                    Text("Peak memory").gridColumnAlignment(.trailing)
                    Text("Active").gridColumnAlignment(.trailing)
                }
                .font(PulseType.sectionLabel)
                .foregroundStyle(.secondary)
                Divider()
                ForEach(rows) { row in
                    GridRow {
                        HStack(spacing: PulseSpacing.small) {
                            HistoryAppIcon(bundlePath: row.bundlePath, kind: row.kind)
                            Text(row.name).lineLimit(1)
                        }
                        Text(PulseFormat.cpuTime(row.cpuSeconds))
                        Text(PulseFormat.percent(row.cpuAverageWhileActive))
                        Text(PulseFormat.percent(row.cpuMax))
                        Text(PulseFormat.bytes(row.memoryAverage))
                        Text(PulseFormat.bytes(row.memoryMax))
                        Text(PulseFormat.duration(TimeInterval(row.activeMinutes * 60)))
                    }
                    .font(PulseType.detail.monospacedDigit())
                }
            }
        }
    }
}

private struct HistoryAppIcon: View {
    let bundlePath: String?
    let kind: ProcessKind
    var body: some View { AppIconView(bundlePath: bundlePath, kind: kind, size: 18) }
}

struct CSVDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText]
    var text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
