import AppIntents
import PulseCore
import PulseDesign
import SwiftUI
import WidgetKit

@main
struct PulseWidgets: WidgetBundle {
    var body: some Widget {
        MacStatusWidget()
        OpenPulseControl()
    }
}

/// CPU, memory, storage and battery. The widget takes its own whole-Mac reading, so it works while the app
/// is closed and the app doesn't need to share any data with it.
struct MacStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "dev.oriv.pulse.status", provider: ReadingProvider()) { entry in
            SizedStatusView(reading: entry.reading)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Mac Status")
        .description("CPU, memory and storage at a glance. Updates about every 15 minutes.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ReadingEntry: TimelineEntry {
    let reading: MacReading
    var date: Date { reading.date }
}

struct ReadingProvider: TimelineProvider {
    func placeholder(in context: Context) -> ReadingEntry { ReadingEntry(reading: .placeholder) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (ReadingEntry) -> Void) {
        if context.isPreview { return completion(ReadingEntry(reading: .placeholder)) }
        Task { completion(ReadingEntry(reading: await .current())) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<ReadingEntry>) -> Void) {
        Task {
            let reading = await MacReading.current()
            // macOS decides the exact time and limits how often widgets run.
            completion(Timeline(entries: [ReadingEntry(reading: reading)], policy: .after(reading.date.addingTimeInterval(15 * 60))))
        }
    }
}

/// Picks the layout for the widget's size.
private struct SizedStatusView: View {
    @Environment(\.widgetFamily) private var family
    let reading: MacReading

    var body: some View { MacStatusView(reading: reading, isWide: family == .systemMedium) }
}

/// A Control Center and menu bar button that opens Oriv Pulse.
struct OpenPulseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "dev.oriv.pulse.open") {
            ControlWidgetButton(action: OpenPulseIntent()) {
                Label("Oriv Pulse", systemImage: "waveform.path.ecg")
            }
        }
        .displayName("Open Oriv Pulse")
        .description("Opens Oriv Pulse.")
    }
}
