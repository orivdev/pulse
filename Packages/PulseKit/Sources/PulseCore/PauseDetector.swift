import Foundation

/// Notices when Pulse itself wasn't allowed to run.
///
/// When a Mac runs out of memory, macOS freezes apps ("paused" in the Force Quit window) until someone
/// resumes them. Pulse can't prevent that, and while frozen it records nothing, so once it runs again it
/// says when it was stopped. Sleep isn't a pause: the clock used here stands still while the Mac sleeps.
public struct PauseDetector: Sendable {
    /// Gaps between readings shorter than this are ordinary (a busy Mac, coalesced timers).
    public static let threshold: Duration = .seconds(180)

    private var last: (instant: SuspendingClock.Instant, date: Date)?

    public init() {}

    /// Forget the last reading, when Pulse stops measuring on purpose (sleep, monitoring paused).
    public mutating func reset() { last = nil }

    /// Call at every reading. Returns the stretch in which Pulse didn't run, if there was one.
    public mutating func check(at instant: SuspendingClock.Instant = .now, date: Date = Date()) -> DateInterval? {
        defer { last = (instant, date) }
        guard let last, instant - last.instant >= Self.threshold, date > last.date else { return nil }
        return DateInterval(start: last.date, end: date)
    }
}
