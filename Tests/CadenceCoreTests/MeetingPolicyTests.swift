import Foundation
import Testing
@testable import CadenceCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func m(_ id: String, at minutes: Double, for length: Double = 30, participation: Participation = .accepted,
               canceled: Bool = false, allDay: Bool = false) -> Meeting {
    var meeting = Meeting(id: id, title: id, start: now.addingTimeInterval(minutes * 60), end: now.addingTimeInterval((minutes + length) * 60),
                          calendar: CalendarInfo(id: "c", title: "c", sourceTitle: "s", color: .gray))
    meeting.participation = participation
    meeting.isAllDay = allDay
    meeting.isCanceled = canceled
    return meeting
}

@Suite("Meeting policy")
struct MeetingPolicyTests {
    @Test func declinedCancelledAndMutedAreQuiet() {
        #expect(MeetingPolicy.isQuiet(m("a", at: 5, participation: .declined), muted: []))
        #expect(MeetingPolicy.isQuiet(m("a", at: 5, canceled: true), muted: []))
        #expect(MeetingPolicy.isQuiet(m("a", at: 5), muted: ["a"]))
        #expect(!MeetingPolicy.isQuiet(m("a", at: 5, participation: .tentative), muted: []))
        #expect(!MeetingPolicy.isQuiet(m("a", at: 5, participation: .pending), muted: []))
    }

    @Test func nextSkipsQuietMeetings() {
        let ms = [m("declined", at: 5, participation: .declined), m("muted", at: 10), m("allday", at: 12, allDay: true), m("real", at: 20)]
        #expect(MeetingPolicy.next(in: ms, now: now, muted: ["muted"])?.id == "real")
    }

    @Test func currentSkipsQuietMeetings() {
        let ms = [m("declined", at: -5, participation: .declined), m("muted", at: -5), m("live", at: -10)]
        #expect(MeetingPolicy.current(in: ms, now: now, muted: ["muted"]).map(\.id) == ["live"])
    }

    @Test func quietIDsAddDeclinedAndCancelled() {
        let ms = [m("d", at: 5, participation: .declined), m("c", at: 5, canceled: true), m("ok", at: 5)]
        #expect(MeetingPolicy.quietIDs(in: ms, muted: ["x"]) == ["d", "c", "x"])
    }
}
