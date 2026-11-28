import Foundation
import Testing
@testable import CadenceCore

@Suite("Daily prep")
struct DailyPrepTests {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()
    private let work = CalendarInfo(id: "c", title: "Work", sourceTitle: "Google", color: .gray)

    /// Monday 7 December 2026 at `h:m` in London.
    private func at(_ h: Int, _ m: Int = 0, day: Int = 7) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!
    }

    private func meeting(_ id: String, _ h: Int, minutes: Double = 30, day: Int = 7, allDay: Bool = false, canceled: Bool = false) -> Meeting {
        Meeting(id: id, title: id, start: at(h, day: day), end: at(h, day: day).addingTimeInterval(minutes * 60),
                isAllDay: allDay, isCanceled: canceled, calendar: work)
    }

    @Test func listsTodaysUpcomingMeetingsWithPrepInOrder() {
        let meetings = [meeting("late", 15), meeting("early", 10), meeting("over", 8), meeting("bare", 11),
                        meeting("tomorrow", 10, day: 8), meeting("allday", 0, allDay: true), meeting("off", 12, canceled: true)]
        let withPrep: Set = ["late", "early", "over", "tomorrow", "allday", "off"]
        let items = DailyPrep.items(meetings, now: at(9), calendar: cal) { m in
            withPrep.contains(m.id) ? MeetingPrep(enrichmentIDs: ["x"]) : nil
        }
        #expect(items.map(\.id) == ["early", "late"])
    }

    @Test func dueAtTheStartOfWorkOrTheFallbackTime() {
        var schedule = WorkSchedule(days: WorkSchedule.weekdays(start: 8 * 60 + 30, end: 17 * 60))
        #expect(DailyPrep.dueTime(on: at(6), schedule: schedule, fallbackMinutes: 9 * 60, calendar: cal) == at(8, 30))
        // Saturday: a day off.
        #expect(DailyPrep.dueTime(on: at(10, day: 12), schedule: schedule, fallbackMinutes: 9 * 60, calendar: cal) == nil)
        schedule.enabled = false
        #expect(DailyPrep.dueTime(on: at(10, day: 12), schedule: schedule, fallbackMinutes: 9 * 60, calendar: cal) == at(9, day: 12))
    }

    @Test func showsOnceADayFromWhenItsDue() {
        let item = DailyPrep.Item(meeting: meeting("m", 14), prep: MeetingPrep(enrichmentIDs: ["x"]))
        let due = at(9)
        #expect(!DailyPrep.shouldShow(now: at(8, 59), due: due, lastShown: nil, items: [item], calendar: cal))
        #expect(DailyPrep.shouldShow(now: at(9), due: due, lastShown: nil, items: [item], calendar: cal))
        // Opened later in the day: still shows.
        #expect(DailyPrep.shouldShow(now: at(13), due: due, lastShown: "prep:2026-12-6", items: [item], calendar: cal))
        // Already shown today, nothing to show, or a day off.
        #expect(!DailyPrep.shouldShow(now: at(13), due: due, lastShown: DailyPrep.dayKey(at(9), calendar: cal), items: [item], calendar: cal))
        #expect(!DailyPrep.shouldShow(now: at(13), due: due, lastShown: nil, items: [], calendar: cal))
        #expect(!DailyPrep.shouldShow(now: at(13), due: nil, lastShown: nil, items: [item], calendar: cal))
        #expect(DailyPrep.dayKey(at(23, 59), calendar: cal) == "prep:2026-12-7")
    }
}
