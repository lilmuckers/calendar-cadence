import Foundation
import Testing
@testable import CadenceCore

private let now = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_800_000_000))!

private func m(_ id: String, at minutes: Double, for length: Double = 30, link: Bool = true) -> Meeting {
    Meeting(id: id, title: id, start: now.addingTimeInterval(minutes * 60), end: now.addingTimeInterval((minutes + length) * 60),
            calendar: CalendarInfo(id: "c", title: "c", sourceTitle: "s", color: .gray),
            joinLink: link ? MeetingLink(service: .zoom, url: URL(string: "https://zoom.us/j/1")!) : nil)
}

@Suite("Live Activity: joined and missed meetings")
struct MissedMeetingTests {
    private func focus(_ ms: [Meeting], joined: Set<String> = [], linger: MissedMeetingLinger = .fiveMinutes) -> ActivityPlanner.Focus? {
        ActivityPlanner.focus(meetings: ms, now: now, isHidden: { _ in false }, hasJoined: { joined.contains($0.id) }, linger: linger)
    }

    @Test func hideDates() {
        let start = now, end = now.addingTimeInterval(1800)
        #expect(MissedMeetingLinger.immediately.hideDate(start: start, end: end) == start)
        #expect(MissedMeetingLinger.twoMinutes.hideDate(start: start, end: end) == start.addingTimeInterval(120))
        #expect(MissedMeetingLinger.indefinitely.hideDate(start: start, end: end) == end)
        // Never outlasts the meeting.
        #expect(MissedMeetingLinger.tenMinutes.hideDate(start: start, end: start.addingTimeInterval(300)) == start.addingTimeInterval(300))
    }

    @Test func upcomingMeetingCarriesItsMissedTime() {
        let f = focus([m("a", at: 10)])
        #expect(f?.meeting.id == "a")
        #expect(f?.live == false)
        #expect(f?.missedUntil == now.addingTimeInterval(15 * 60))
    }

    @Test func startedUnjoinedIsMissedUntilLingerIsUp() {
        let f = focus([m("a", at: -3)])
        #expect(f?.meeting.id == "a")
        #expect(f?.live == false)
        #expect(focus([m("a", at: -6)]) == nil)
        #expect(focus([m("a", at: -1)], linger: .immediately) == nil)
        #expect(focus([m("a", at: -25)], linger: .indefinitely)?.meeting.id == "a")
        #expect(focus([m("a", at: -31)], linger: .indefinitely) == nil)
    }

    @Test func joinedMeetingGoesAway() {
        #expect(focus([m("a", at: -3)], joined: ["a"]) == nil)
        // Joined early: drops out before it starts too, and the next one takes over.
        #expect(focus([m("a", at: 2), m("b", at: 40)], joined: ["a"])?.meeting.id == "b")
    }

    @Test func meetingWithoutLinkCountsDownToItsEnd() {
        let f = focus([m("a", at: -3, link: false)])
        #expect(f?.live == true)
        #expect(f?.missedUntil == nil)
    }

    @Test func nextMeetingTakesOverFromAMissedOne() {
        #expect(focus([m("a", at: -6), m("b", at: 20)])?.meeting.id == "b")
        // Still missed, but the next one is close: the next one wins (as on the Mac's panel).
        #expect(focus([m("a", at: -2), m("b", at: 5)])?.meeting.id == "b")
    }

    @Test func snapshotJoinedIDsRoundTrip() throws {
        let snap = CompanionSnapshot(macName: "Mac", generatedAt: now, meetings: [], joinedIDs: ["a"])
        let data = try JSONEncoder().encode(snap)
        #expect(try JSONDecoder().decode(CompanionSnapshot.self, from: data).joinedIDs == ["a"])
    }

    // Issue #102: the day's first meeting, opened at 07:30 (from the morning summary), dropped off the
    // Live Activity for the rest of the morning. Only a join near the start counts.
    @Test func onlyAJoinNearTheStartCounts() {
        let nine = m("nine", at: 90, for: 60)
        #expect(!ActivityPlanner.countsAsJoin(nine, at: now))                               // 90 min early
        #expect(!ActivityPlanner.countsAsJoin(nine, at: nine.start.addingTimeInterval(-16 * 60)))
        #expect(ActivityPlanner.countsAsJoin(nine, at: nine.start.addingTimeInterval(-15 * 60)))
        #expect(ActivityPlanner.countsAsJoin(nine, at: nine.start))
        #expect(ActivityPlanner.countsAsJoin(nine, at: nine.end.addingTimeInterval(-1)))
        #expect(!ActivityPlanner.countsAsJoin(nine, at: nine.end))
    }

    @Test func clashingMorningWithTheFirstMeetingNotJoinedShowsTheFirst() {
        // 09:00–10:00 and 09:30–10:00 (muted by the clash choice), then 10:00–11:00, seen at 07:33.
        let nine = m("nine", at: -27, for: 60), half = m("half", at: 3, for: 30), ten = m("ten", at: 33, for: 60)
        let at = now.addingTimeInterval(-87 * 60)
        let f = ActivityPlanner.focus(meetings: [nine, half, ten], now: at, isHidden: { $0.id == "half" },
                                      hasJoined: { _ in false }, linger: .fiveMinutes)
        #expect(f?.meeting.id == "nine")
    }

    @Test func tappingTheActivityJoinsOnlyDuringTheMeeting() {
        let nine = m("nine", at: 90, for: 60)
        #expect(!ActivityPlanner.tapJoins(nine, at: now))
        #expect(!ActivityPlanner.tapJoins(nine, at: nine.start.addingTimeInterval(-1)))
        #expect(ActivityPlanner.tapJoins(nine, at: nine.start))
        #expect(ActivityPlanner.tapJoins(nine, at: nine.end.addingTimeInterval(-1)))
        #expect(!ActivityPlanner.tapJoins(nine, at: nine.end))
    }

    // Issue #170: a joined meeting counts down to its end, and back-to-backs show what's next.
    @Test func joinedMeetingCountsDownToItsEndWhenKept() {
        let f = ActivityPlanner.focus(meetings: [m("a", at: -3)], now: now, isHidden: { _ in false },
                                      hasJoined: { _ in true }, linger: .fiveMinutes, keepJoined: true)
        #expect(f?.meeting.id == "a")
        #expect(f?.live == true)
        #expect(f?.missedUntil == nil)
    }

    @Test func nextMeetingWinsWithinTheLead() {
        let ms = [m("a", at: -10, link: false), m("b", at: 20, link: false)]
        let plan: (TimeInterval) -> String? = { within in
            ActivityPlanner.focus(meetings: ms, now: now, isHidden: { _ in false }, hasJoined: { _ in false },
                                  linger: .fiveMinutes, nextWithin: within)?.meeting.id
        }
        #expect(plan(600) == "a")
        #expect(plan(25 * 60) == "b")
    }

    @Test func meetingInProgressDropsOutWhenNotShown() {
        let f = ActivityPlanner.focus(meetings: [m("a", at: -3, link: false), m("b", at: 60, link: false)], now: now,
                                      isHidden: { _ in false }, hasJoined: { _ in false }, linger: .fiveMinutes,
                                      showInProgress: false)
        #expect(f?.meeting.id == "b")
        #expect(f?.live == false)
    }
}
