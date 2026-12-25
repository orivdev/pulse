import Foundation
import PulseCore
import PulseStore

/// The time ranges offered wherever Pulse shows history. Ranges up to a day use minute rows; longer
/// ones use hourly summaries, kept for as long as Settings ▸ Privacy says.
enum HistoryRange: Int, CaseIterable, Identifiable {
    case hour = 1, sixHours = 6, day = 24, week = 168, month = 720

    var id: Int { rawValue }

    /// `--range 7d` opens History, Power and the app inspector on that range.
    static let launch: HistoryRange? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "--range"), index + 1 < arguments.count else { return nil }
        return allCases.first { $0.shortTitle == arguments[index + 1] }
    }()

    var title: String {
        switch self {
        case .hour: "1 Hour"
        case .sixHours: "6 Hours"
        case .day: "24 Hours"
        case .week: "7 Days"
        case .month: "30 Days"
        }
    }

    /// Fits five segments in a toolbar or the inspector.
    var shortTitle: String {
        switch self {
        case .hour: "1h"
        case .sixHours: "6h"
        case .day: "24h"
        case .week: "7d"
        case .month: "30d"
        }
    }

    var seconds: TimeInterval { TimeInterval(rawValue) * 3600 }

    var interval: DateInterval {
        let now = Date()
        return DateInterval(start: now.addingTimeInterval(-seconds), end: now)
    }

    var isHourly: Bool { self == .week || self == .month }

    /// "Average each minute" or "Average each hour".
    var averageCaption: String { isHourly ? "Average each hour" : "Average each minute" }

    /// "in the last 7 days"
    var phrase: String { "the last \(title.lowercased())" }

    /// A moment's label: just the time within a day, with the day on longer ranges.
    func moment(_ date: Date) -> String {
        guard isHourly else { return date.formatted(date: .omitted, time: .shortened) }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }
}
