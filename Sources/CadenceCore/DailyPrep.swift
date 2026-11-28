import Foundation

/// The once-a-day "what needs prep today" card: which meetings, and when to show it.
public enum DailyPrep {
    public struct Item: Equatable, Sendable, Identifiable {
        public var meeting: Meeting
        public var prep: MeetingPrep
        public var id: String { meeting.id }
        public init(meeting: Meeting, prep: MeetingPrep) { self.meeting = meeting; self.prep = prep }
    }

    /// Today's meetings that haven't ended and have a pre-read or prep, in time order.
    public static func items(_ meetings: [Meeting], now: Date, calendar: Calendar = .current,
                             prep: (Meeting) -> MeetingPrep?) -> [Item] {
        meetings
            .filter { !$0.isAllDay && !$0.isCanceled && $0.end > now && calendar.isDate($0.start, inSameDayAs: now) }
            .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
            .compactMap { m in prep(m).map { Item(meeting: m, prep: $0) } }
    }

    /// When today's card is due: the start of working hours, or `fallbackMinutes` after midnight when the
    /// schedule is off. Nil on a day off.
    public static func dueTime(on date: Date, schedule: WorkSchedule, fallbackMinutes: Int, calendar: Calendar = .current) -> Date? {
        if schedule.enabled { return schedule.hours(on: date, calendar: calendar)?.start }
        return WorkSchedule.at(fallbackMinutes, calendar.startOfDay(for: date), calendar)
    }

    /// Key for "already shown today", so it shows once a day however often Cadence restarts.
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "prep:\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    /// Whether to show the card now: it's due, it hasn't been shown today, and there's something on it.
    /// Opening Cadence later in the day shows it then, while any of those meetings is still to come.
    public static func shouldShow(now: Date, due: Date?, lastShown: String?, items: [Item], calendar: Calendar = .current) -> Bool {
        guard let due, now >= due, !items.isEmpty else { return false }
        return lastShown != dayKey(now, calendar: calendar)
    }
}
