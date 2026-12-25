import SwiftUI

/// 1h | 6h | 24h | 7d | 30d, used by History, Power and the app inspector.
struct HistoryRangePicker: View {
    @Binding var range: HistoryRange

    var body: some View {
        Picker("Range", selection: $range) {
            ForEach(HistoryRange.allCases) { range in
                Text(range.shortTitle).accessibilityLabel(range.title).help(range.title).tag(range)
            }
        }
        .pickerStyle(.segmented)
        .help("Up to 24 hours in minutes; 7 and 30 days in hourly summaries")
    }
}
