import Foundation
import Testing
@testable import CadenceCore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func m(_ id: String, at minutes: Double, for length: Double = 30) -> Meeting {
    Meeting(id: id, title: id, start: t0.addingTimeInterval(minutes * 60), end: t0.addingTimeInterval((minutes + length) * 60),
            calendar: CalendarInfo(id: "c", title: "c", sourceTitle: "s", color: .gray))
}

/// Drives a tracker on a fake clock, one sample every 2 seconds.
private struct Run {
    var tracker = MeetingEndTracker(grace: 10, timeout: 60)
    var clock = t0
    var events: [MeetingEndTracker.Event] = []

    mutating func step(_ seconds: TimeInterval = 2, mic: Bool?, meeting: String? = "a") {
        clock = clock.addingTimeInterval(seconds)
        events += tracker.sample(now: clock, micInUse: mic, meetingID: meeting)
    }

    mutating func hold(_ seconds: TimeInterval, mic: Bool?, meeting: String? = "a") {
        var left = seconds
        while left > 0 { step(min(2, left), mic: mic, meeting: meeting); left -= 2 }
    }
}

@Suite("Meeting end detection")
struct MeetingEndTests {
    @Test func noCallNoPrompt() {
        var r = Run()
        r.hold(300, mic: false)
        #expect(r.events.isEmpty)
        #expect(r.tracker.phase == .idle)
    }

    @Test func briefDropIsABlip() {
        var r = Run()
        r.hold(20, mic: true)
        r.hold(6, mic: false)
        r.hold(20, mic: true)
        #expect(r.events.isEmpty)
        #expect(r.tracker.phase == .inCall(meetingID: "a"))
    }

    @Test func longDropAsksThenCallBackCancels() {
        var r = Run()
        r.hold(20, mic: true)
        r.hold(12, mic: false)
        #expect(r.events == [.ask(meetingID: "a")])
        #expect(r.tracker.asking == "a")
        r.step(mic: true)
        #expect(r.events.last == .cancelled(meetingID: "a"))
        #expect(r.tracker.asking == nil)
        #expect(r.tracker.ended.isEmpty)
    }

    @Test func unansweredPromptEndsAtWhenTheCallStopped() {
        var r = Run()
        r.hold(20, mic: true)
        let stopped = r.clock.addingTimeInterval(2)
        r.hold(12 + 60, mic: false)
        #expect(r.events == [.ask(meetingID: "a"), .ended(meetingID: "a", at: stopped)])
        #expect(r.tracker.ended["a"] == stopped)
        // Stays ended: no more prompts.
        r.hold(60, mic: false)
        #expect(r.events.count == 2)
    }

    @Test func timeoutZeroNeverEndsByItself() {
        var r = Run()
        r.tracker.timeout = 0
        r.hold(20, mic: true)
        r.hold(600, mic: false)
        #expect(r.events == [.ask(meetingID: "a")])
        #expect(r.tracker.asking == "a")
    }

    @Test func callBackAfterTimeoutReopens() {
        var r = Run()
        r.hold(20, mic: true)
        r.hold(80, mic: false)
        #expect(r.tracker.ended["a"] != nil)
        r.step(mic: true)
        #expect(r.events.last == .resumed(meetingID: "a"))
        #expect(r.tracker.ended["a"] == nil)
        #expect(r.tracker.phase == .inCall(meetingID: "a"))
    }

    @Test func userEndStaysEndedEvenIfMicComesBack() {
        var r = Run()
        r.hold(20, mic: true)
        r.hold(12, mic: false)
        let event = r.tracker.end("a", now: r.clock)
        guard case .ended("a", let at) = event else { Issue.record("not ended"); return }
        #expect(at < r.clock) // when the call stopped, not when the button was pressed
        r.hold(10, mic: true) // e.g. straight into another call
        #expect(r.tracker.ended["a"] != nil)
        #expect(!r.events.contains(.resumed(meetingID: "a")))
    }

    @Test func stillInMeetingWaitsForTheCallAgain() {
        var r = Run()
        r.hold(20, mic: true)
        r.hold(12, mic: false)
        r.tracker.keepOpen("a")
        r.hold(300, mic: false)
        #expect(r.events == [.ask(meetingID: "a")])
        r.hold(4, mic: true)
        r.hold(12, mic: false)
        #expect(r.events == [.ask(meetingID: "a"), .ask(meetingID: "a")])
    }

    @Test func unreadableMicChangesNothing() {
        var r = Run()
        r.hold(20, mic: true)
        r.hold(120, mic: nil)
        #expect(r.events.isEmpty)
        #expect(r.tracker.phase == .inCall(meetingID: "a"))
    }

    @Test func sleepRestartsTheClock() {
        var r = Run()
        r.hold(20, mic: true)
        r.hold(4, mic: false)
        // Asleep for ten minutes, wakes with no call: the quiet time starts over, no prompt at once.
        r.step(600, mic: false)
        #expect(r.events.isEmpty)
        r.hold(12, mic: false)
        #expect(r.events == [.ask(meetingID: "a")])
        // Asleep with the prompt up: the user gets the whole timeout again after waking.
        r.step(600, mic: false)
        r.hold(30, mic: false)
        #expect(r.events.count == 1)
        r.hold(32, mic: false)
        #expect(r.events.last.map { if case .ended = $0 { true } else { false } } == true)
    }

    @Test func meetingMovingOnClosesThePrompt() {
        var r = Run()
        r.hold(20, mic: true)
        r.hold(12, mic: false)
        r.step(mic: false, meeting: nil) // its time's up
        #expect(r.events == [.ask(meetingID: "a"), .cancelled(meetingID: "a")])
        #expect(r.tracker.phase == .idle)
        #expect(r.tracker.ended.isEmpty)
    }

    @Test func nextMeetingStartsFresh() {
        var r = Run()
        r.hold(20, mic: true)
        r.hold(4, mic: true, meeting: "b")
        r.hold(12, mic: false, meeting: "b")
        #expect(r.events == [.ask(meetingID: "b")])
    }

    @Test func reopenUndoesAnEnd() {
        var r = Run()
        _ = r.tracker.end("a", now: r.clock)
        r.tracker.reopen("a")
        #expect(r.tracker.ended.isEmpty)
        r.hold(4, mic: true)
        r.hold(12, mic: false)
        #expect(r.events == [.ask(meetingID: "a")])
    }

    @Test func pruneDropsGoneMeetings() {
        var t = MeetingEndTracker(ended: ["a": t0, "b": t0])
        t.prune(keeping: ["b"])
        #expect(t.ended == ["b": t0])
    }

    @Test func callMeetingPrefersJoinedElseTheOnlyOne() {
        let a = m("a", at: -10), b = m("b", at: -5)
        #expect(MeetingEnd.callMeeting(current: [a], joinedIDs: [])?.id == "a")
        #expect(MeetingEnd.callMeeting(current: [a, b], joinedIDs: []) == nil)
        #expect(MeetingEnd.callMeeting(current: [a, b], joinedIDs: ["a"])?.id == "a")
        #expect(MeetingEnd.callMeeting(current: [a, b], joinedIDs: ["a", "b"])?.id == "b")
        #expect(MeetingEnd.callMeeting(current: [], joinedIDs: ["a"]) == nil)
    }

    @Test func applyingEarlyEnds() {
        let a = m("a", at: -10), b = m("b", at: -5)
        let out = MeetingEnd.applying(["a": t0, "b": t0.addingTimeInterval(-3600)], to: [a, b])
        #expect(out[0].end == t0)
        #expect(out[1].end == b.start) // never before it started
        // An "end" after the scheduled end changes nothing.
        #expect(MeetingEnd.applying(["a": a.end.addingTimeInterval(60)], to: [a])[0].end == a.end)
    }

    @Test func pausedPlaybackResumesOnlyIfUntouched() {
        let p = PausedPlayback(meetingID: "a", trackID: "t1", at: t0)
        #expect(p.shouldResume(endedID: "a", isPlaying: false, trackID: "t1"))
        #expect(!p.shouldResume(endedID: "b", isPlaying: false, trackID: "t1"))
        #expect(!p.shouldResume(endedID: "a", isPlaying: true, trackID: "t1"))
        #expect(!p.shouldResume(endedID: "a", isPlaying: false, trackID: "t2"))
        #expect(PausedPlayback(meetingID: "a", trackID: nil, at: t0).shouldResume(endedID: "a", isPlaying: false, trackID: "t2"))
    }

    @Test func snapshotCarriesEarlyEnds() throws {
        let snap = CompanionSnapshot(macName: "Mac", generatedAt: t0, meetings: [], earlyEnds: ["a": t0])
        let data = try JSONEncoder().encode(snap)
        #expect(try JSONDecoder().decode(CompanionSnapshot.self, from: data).earlyEnds == ["a": t0])
        let old = CompanionSnapshot(macName: "Mac", generatedAt: t0, meetings: [])
        #expect(try JSONDecoder().decode(CompanionSnapshot.self, from: JSONEncoder().encode(old)).earlyEnds == nil)
    }

    @Test func earlyEndsSpreadAcrossMacs() {
        let one = m("mac1-a", at: -10)
        var two = one
        two.id = "mac2-a"
        let agenda = MultiMacAgenda(agendas: [
            MacAgenda(macID: "1", snapshot: CompanionSnapshot(macName: "1", generatedAt: t0, meetings: [one], earlyEnds: ["mac1-a": t0])),
            MacAgenda(macID: "2", snapshot: CompanionSnapshot(macName: "2", generatedAt: t0, meetings: [two])),
        ])
        #expect(agenda.earlyEnds == ["mac1-a": t0, "mac2-a": t0])
    }
}
