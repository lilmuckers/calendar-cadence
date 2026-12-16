import Foundation

/// Which days make up a week for the look-ahead: the working week or the whole week. Weeks always
/// start on Monday.
public enum WeekSpan: String, Codable, CaseIterable, Sendable {
    case mondayToSunday, mondayToFriday

    public var label: String {
        switch self {
        case .mondayToSunday: "Monday to Sunday"
        case .mondayToFriday: "Monday to Friday"
        }
    }

    var lastDayName: String { self == .mondayToSunday ? "Sunday" : "Friday" }
}

/// How far ahead Cadence loads meetings. Deliberately short: what isn't loaded can't nag you, so a
/// holiday next week stays out of sight until it's close. Every window starts at the start of today.
public struct LookAhead: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable {
        /// Today and the next `days - 1` days.
        case days
        /// Today to the end of this week.
        case thisWeek
        /// This week and the `weeks - 1` after it.
        case weeks

        public var label: String {
            switch self {
            case .days: "Number of days"
            case .thisWeek: "This week"
            case .weeks: "Number of weeks"
            }
        }
    }

    public static let dayRange = 1...28
    public static let weekRange = 2...8

    public var mode: Mode = .days
    public var days = 2
    public var weeks = 2
    public var week: WeekSpan = .mondayToSunday

    public init(mode: Mode = .days, days: Int = 2, weeks: Int = 2, week: WeekSpan = .mondayToSunday) {
        self.mode = mode
        self.days = days
        self.weeks = weeks
        self.week = week
    }

    /// The days to load: the start of today up to the start of the first day not loaded.
    public func window(from now: Date, calendar: Calendar = .current) -> Range<Date> {
        let today = calendar.startOfDay(for: now)
        let count: Int
        switch mode {
        case .days: count = days.clamped(to: Self.dayRange)
        case .thisWeek: count = daysToEndOfWeek(from: today, calendar: calendar)
        case .weeks: count = daysToEndOfWeek(from: today, calendar: calendar) + 7 * (weeks.clamped(to: Self.weekRange) - 1)
        }
        let end = calendar.date(byAdding: .day, value: count, to: today) ?? today.addingTimeInterval(Double(count) * 86_400)
        return today..<end
    }

    /// Days from `today` to the last day of its week, both included. On a weekend with a Monday to
    /// Friday week, this week is over, so the coming one counts as "this week".
    private func daysToEndOfWeek(from today: Date, calendar: Calendar) -> Int {
        let weekday = calendar.component(.weekday, from: today)
        // Days since Monday: Monday 0 … Sunday 6.
        let sinceMonday = (weekday + 5) % 7
        let lastDay = week == .mondayToSunday ? 6 : 4
        return sinceMonday <= lastDay ? lastDay - sinceMonday + 1 : 7 - sinceMonday + lastDay + 1
    }

    /// "today and tomorrow", "today and the next 4 days", "this week, to Sunday", "this week and
    /// next, to Friday", "this week and the next 2, to Sunday".
    public var summary: String {
        switch mode {
        case .days:
            let n = days.clamped(to: Self.dayRange)
            return n == 1 ? "today" : n == 2 ? "today and tomorrow" : "today and the next \(n - 1) days"
        case .thisWeek:
            return "this week, to \(week.lastDayName)"
        case .weeks:
            let n = weeks.clamped(to: Self.weekRange)
            return (n == 2 ? "this week and next" : "this week and the next \(n - 1)") + ", to \(week.lastDayName)"
        }
    }
}

extension LookAhead {
    // Tolerate partial or older blobs: a missing key keeps its default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LookAhead()
        mode = (try? c.decodeIfPresent(Mode.self, forKey: .mode)) ?? d.mode
        days = (try? c.decodeIfPresent(Int.self, forKey: .days)) ?? d.days
        weeks = (try? c.decodeIfPresent(Int.self, forKey: .weeks)) ?? d.weeks
        week = (try? c.decodeIfPresent(WeekSpan.self, forKey: .week)) ?? d.week
    }
}

private extension Int {
    func clamped(to range: ClosedRange<Int>) -> Int { Swift.min(Swift.max(self, range.lowerBound), range.upperBound) }
}
