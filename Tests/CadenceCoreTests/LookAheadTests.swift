import Foundation
import Testing
@testable import CadenceCore

@Suite("Look-ahead window")
struct LookAheadTests {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    /// 14:00 on a day of the week of 14 December 2026 (Monday 14th … Sunday 20th).
    private func day(_ dayOfMonth: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: dayOfMonth, hour: 14))!
    }

    /// How many days the window covers, and the first day after it (day of month).
    private func span(_ look: LookAhead, on dayOfMonth: Int) -> (days: Int, endsBefore: Int) {
        let w = look.window(from: day(dayOfMonth), calendar: cal)
        #expect(w.lowerBound == cal.startOfDay(for: day(dayOfMonth)))
        let days = cal.dateComponents([.day], from: w.lowerBound, to: w.upperBound).day!
        return (days, cal.component(.day, from: w.upperBound))
    }

    @Test func defaultIsTodayAndTomorrowWhateverTheDay() {
        for d in 14...20 { #expect(span(LookAhead(), on: d).days == 2) }
        #expect(LookAhead().summary == "today and tomorrow")
    }

    @Test func numberOfDaysCountsToday() {
        #expect(span(LookAhead(mode: .days, days: 1), on: 16).days == 1)
        #expect(span(LookAhead(mode: .days, days: 5), on: 16) == (5, 21))
        #expect(span(LookAhead(mode: .days, days: 0), on: 16).days == 1) // clamped
        #expect(span(LookAhead(mode: .days, days: 500), on: 16).days == LookAhead.dayRange.upperBound)
    }

    @Test func thisWeekMondayToSunday() {
        let look = LookAhead(mode: .thisWeek)
        #expect(span(look, on: 14) == (7, 21)) // Monday: the whole week
        #expect(span(look, on: 16) == (5, 21)) // Wednesday → Sunday
        #expect(span(look, on: 20) == (1, 21)) // Sunday: just today
    }

    @Test func thisWeekMondayToFriday() {
        let look = LookAhead(mode: .thisWeek, week: .mondayToFriday)
        #expect(span(look, on: 14) == (5, 19)) // Monday → Friday
        #expect(span(look, on: 18) == (1, 19)) // Friday: just today
        // The weekend: this working week is over, so the coming one counts.
        #expect(span(look, on: 19) == (7, 26)) // Saturday → next Friday
        #expect(span(look, on: 20) == (6, 26)) // Sunday → next Friday
    }

    @Test func numberOfWeeksIncludesThisWeek() {
        #expect(span(LookAhead(mode: .weeks, weeks: 2), on: 16) == (12, 28)) // Wed → Sunday week
        #expect(span(LookAhead(mode: .weeks, weeks: 2, week: .mondayToFriday), on: 16) == (10, 26))
        #expect(span(LookAhead(mode: .weeks, weeks: 3, week: .mondayToFriday), on: 19).days == 21) // Sat: the coming week and two more, to Friday
    }

    @Test func decodesPartialBlobs() throws {
        let look = try JSONDecoder().decode(LookAhead.self, from: Data(#"{"mode":"weeks"}"#.utf8))
        #expect(look == LookAhead(mode: .weeks))
        let junk = try JSONDecoder().decode(LookAhead.self, from: Data(#"{"mode":"fortnight","days":3}"#.utf8))
        #expect(junk == LookAhead(mode: .days, days: 3))
    }

    @Test func summaries() {
        #expect(LookAhead(mode: .days, days: 5).summary == "today and the next 4 days")
        #expect(LookAhead(mode: .thisWeek, week: .mondayToFriday).summary == "this week, to Friday")
        #expect(LookAhead(mode: .weeks, weeks: 2).summary == "this week and next, to Sunday")
        #expect(LookAhead(mode: .weeks, weeks: 4).summary == "this week and the next 3, to Sunday")
    }
}
