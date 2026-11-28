import Foundation
import Testing
@testable import CadenceCore

@Suite("Clash resolution")
struct ClashResolutionTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let work = CalendarInfo(id: "c", title: "Work", sourceTitle: "Google", color: .gray)

    private func meeting(_ id: String, at minutes: Double = 0, participation: Participation = .accepted,
                         canceled: Bool = false, organizer: String? = "boss@example.com",
                         me: String? = "me@example.com") -> Meeting {
        Meeting(id: id, title: id, start: t0.addingTimeInterval(minutes * 60), end: t0.addingTimeInterval((minutes + 30) * 60),
                isCanceled: canceled, calendar: work, organizerEmail: organizer,
                attendees: me.map { [Attendee(email: $0, isSelf: true)] } ?? [], participation: participation)
    }

    @Test func othersAreEveryRealMeetingButTheOneKept() {
        let clash = Clash(meetings: [meeting("a"), meeting("b", at: 10), meeting("c", at: 15)])
        #expect(ClashResolution.others(in: clash, keeping: "b").map(\.id) == ["a", "c"])
        #expect(ClashResolution.others(in: clash, keeping: "all").isEmpty)
        #expect(ClashResolution.others(in: clash, keeping: nil).isEmpty)
        #expect(ClashResolution.others(in: clash, keeping: "gone").isEmpty)
    }

    @Test func keepingABreakLeavesTheMeetingsAndKeepingAMeetingLeavesNoBreak() {
        let lunch = Meeting(id: "\(WorkSchedule.breakIDPrefix)lunch:1", title: "Lunch", start: t0, end: t0.addingTimeInterval(3600), calendar: work)
        let clash = Clash(meetings: [lunch, meeting("a")])
        #expect(ClashResolution.others(in: clash, keeping: lunch.id).map(\.id) == ["a"])
        #expect(ClashResolution.others(in: clash, keeping: "a").isEmpty)
    }

    @Test func onlyLiveInvitationsFromSomeoneElseAreDeclinable() {
        let now = t0.addingTimeInterval(-60)
        #expect(ClashResolution.isDeclinable(meeting("a"), now: now))
        #expect(ClashResolution.isDeclinable(meeting("p", participation: .pending), now: now))
        #expect(!ClashResolution.isDeclinable(meeting("d", participation: .declined), now: now))
        #expect(!ClashResolution.isDeclinable(meeting("x", canceled: true), now: now))
        #expect(!ClashResolution.isDeclinable(meeting("over"), now: t0.addingTimeInterval(3600)))
        #expect(!ClashResolution.isDeclinable(meeting("mine", organizer: "Me@Example.com"), now: now))
        // Unknown organizer or self: let the source decide.
        #expect(ClashResolution.isDeclinable(meeting("u", organizer: nil), now: now))
        #expect(ClashResolution.isDeclinable(meeting("v", me: nil), now: now))
    }

    @Test func notesAreTrimmedCappedAndNeverEmpty() {
        #expect(ClashResolution.notes.first == "Sorry, I need to attend another meeting.")
        #expect(ClashResolution.cleanNote("  \n ") == nil)
        #expect(ClashResolution.cleanNote("  Sorry!\n") == "Sorry!")
        #expect(ClashResolution.cleanNote(String(repeating: "a", count: 900))?.count == ClashResolution.maxNoteLength)
    }

    @Test func retryGoesOnlyToTheOnesThatFailed() {
        let picked = ["a", "b", "c", "d"]
        let outcomes: [String: ClashResolution.Outcome] = ["a": .sent, "b": .failed("HTTP 500"), "c": .sending]
        #expect(ClashResolution.pending(picked, outcomes: outcomes) == ["b", "d"])
        #expect(ClashResolution.pending(picked, outcomes: [:]) == picked)
    }
}
