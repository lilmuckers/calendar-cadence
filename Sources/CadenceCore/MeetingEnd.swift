import Foundation

/// Works out that a meeting ended early from the call going quiet: the microphone was in use during
/// the meeting, then stopped. A short gap is a blip (a reconnect, switching headphones); a longer one
/// asks "Meeting over?"; no answer and no call coming back within the timeout ends it.
///
/// Fed one sample every couple of seconds while a meeting is on. Pure, so it can run on a fake clock.
public struct MeetingEndTracker: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// No call seen for the meeting on now.
        case idle
        /// The call's running (the microphone is in use).
        case inCall(meetingID: String)
        /// The call went quiet at `since`; not long enough to ask yet.
        case quiet(meetingID: String, since: Date)
        /// Asking whether the meeting's over, since `asked`. `quietSince` is when the call stopped.
        case asking(meetingID: String, quietSince: Date, asked: Date)
        /// The user said they're still in it: not asked again until the call's been seen again.
        case keptOpen(meetingID: String)
    }

    public enum Event: Equatable, Sendable {
        /// Show the "Meeting over?" prompt.
        case ask(meetingID: String)
        /// Close the prompt: the call came back, or the meeting moved on.
        case cancelled(meetingID: String)
        /// The meeting's over, effective `at`.
        case ended(meetingID: String, at: Date)
        /// A meeting that was ended by the timeout has its call back: it's on again.
        case resumed(meetingID: String)
    }

    /// How long the call can drop before asking (reconnects, headphones switching over).
    public var grace: TimeInterval
    /// How long an unanswered prompt waits before ending the meeting; 0 = never by itself.
    public var timeout: TimeInterval
    /// A gap between samples longer than this is the Mac sleeping: what was heard before doesn't count.
    public var sleepGap: TimeInterval

    public private(set) var phase: Phase = .idle
    /// Meetings that ended early → when.
    public private(set) var ended: [String: Date]
    /// Ended by the timeout rather than by the user, so a call coming back can undo it.
    public private(set) var autoEnded: Set<String> = []
    private var lastSample: Date?

    public init(grace: TimeInterval = 10, timeout: TimeInterval = 60, sleepGap: TimeInterval = 30,
                ended: [String: Date] = [:]) {
        self.grace = grace
        self.timeout = timeout
        self.sleepGap = sleepGap
        self.ended = ended
    }

    /// The meeting being asked about, if any.
    public var asking: String? {
        if case .asking(let id, _, _) = phase { return id }
        return nil
    }

    /// One look at the microphone. `meeting` is the meeting on now that a call would belong to
    /// (nil when there's none, or it's ambiguous); `micInUse` nil when it couldn't be read.
    public mutating func sample(now: Date, micInUse: Bool?, meetingID: String?) -> [Event] {
        var events: [Event] = []
        let slept = lastSample.map { now.timeIntervalSince($0) > sleepGap || now < $0 } ?? false
        lastSample = now

        // The meeting moved on (its time's up, or another took over): let go of the old one.
        if let current = phase.meetingID, current != meetingID {
            if case .asking = phase { events.append(.cancelled(meetingID: current)) }
            phase = .idle
        }
        guard let meetingID, let micInUse else { return events }

        if ended[meetingID] != nil {
            // A call back in a meeting the timeout ended: it wasn't over after all.
            if micInUse, autoEnded.contains(meetingID) {
                ended[meetingID] = nil
                autoEnded.remove(meetingID)
                phase = .inCall(meetingID: meetingID)
                events.append(.resumed(meetingID: meetingID))
            }
            return events
        }

        switch phase {
        case .idle, .keptOpen:
            if micInUse { phase = .inCall(meetingID: meetingID) }
        case .inCall:
            if !micInUse { phase = .quiet(meetingID: meetingID, since: now) }
        case .quiet(_, let since):
            if micInUse {
                phase = .inCall(meetingID: meetingID)
            } else if slept {
                phase = .quiet(meetingID: meetingID, since: now)
            } else if now.timeIntervalSince(since) >= grace {
                phase = .asking(meetingID: meetingID, quietSince: since, asked: now)
                events.append(.ask(meetingID: meetingID))
            }
        case .asking(_, let quietSince, let asked):
            if micInUse {
                phase = .inCall(meetingID: meetingID)
                events.append(.cancelled(meetingID: meetingID))
            } else if slept {
                // Asleep with the prompt up: give the user the full time again now they're back.
                phase = .asking(meetingID: meetingID, quietSince: quietSince, asked: now)
            } else if timeout > 0, now.timeIntervalSince(asked) >= timeout {
                ended[meetingID] = quietSince
                autoEnded.insert(meetingID)
                phase = .idle
                events.append(.ended(meetingID: meetingID, at: quietSince))
            }
        }
        return events
    }

    /// "End meeting": over now (or from when the call stopped, if it had).
    public mutating func end(_ meetingID: String, now: Date) -> Event {
        var at = now
        if case .asking(meetingID, let quietSince, _) = phase { at = quietSince }
        if case .quiet(meetingID, let since) = phase { at = since }
        ended[meetingID] = at
        autoEnded.remove(meetingID)
        if phase.meetingID == meetingID { phase = .idle }
        return .ended(meetingID: meetingID, at: at)
    }

    /// "Still in meeting": close the prompt and don't ask again until the call's been back.
    public mutating func keepOpen(_ meetingID: String) {
        guard phase.meetingID == meetingID else { return }
        phase = .keptOpen(meetingID: meetingID)
    }

    /// Undo an early end (from the menu): the meeting's on again.
    public mutating func reopen(_ meetingID: String) {
        ended[meetingID] = nil
        autoEnded.remove(meetingID)
        phase = .keptOpen(meetingID: meetingID)
    }

    /// Forgets early ends for meetings that aren't around any more.
    public mutating func prune(keeping ids: Set<String>) {
        ended = ended.filter { ids.contains($0.key) }
        autoEnded.formIntersection(ids)
    }
}

extension MeetingEndTracker.Phase {
    var meetingID: String? {
        switch self {
        case .idle: nil
        case .inCall(let id), .quiet(let id, _), .asking(let id, _, _), .keptOpen(let id): id
        }
    }
}

public enum MeetingEnd {
    /// Which meeting on now a call belongs to: one joined from Cadence if there is one, else the only
    /// meeting on. Nil when there's none or it can't tell (overlapping meetings, none joined).
    public static func callMeeting(current: [Meeting], joinedIDs: Set<String>) -> Meeting? {
        let joined = current.filter { joinedIDs.contains($0.id) }
        if let last = joined.max(by: { $0.start < $1.start }) { return last }
        return current.count == 1 ? current[0] : nil
    }

    /// `meetings` with the early ends applied: each ended meeting finishes when it ended.
    public static func applying(_ ended: [String: Date], to meetings: [Meeting]) -> [Meeting] {
        guard !ended.isEmpty else { return meetings }
        return meetings.map { m in
            guard let at = ended[m.id], at < m.end else { return m }
            var m = m
            m.end = max(m.start, at)
            return m
        }
    }
}

/// What Cadence paused for a meeting on one device, so it can carry on once the meeting ends early.
/// Only played again if it's still paused on the same track: anything the user did since wins.
public struct PausedPlayback: Equatable, Sendable {
    public var meetingID: String
    public var trackID: String?
    public var at: Date

    public init(meetingID: String, trackID: String?, at: Date) {
        self.meetingID = meetingID
        self.trackID = trackID
        self.at = at
    }

    /// Whether to resume now that `endedID` ended: it's the meeting this was paused for (the alert's
    /// meeting), the player's still paused, and on the same track (when the track's known).
    public func shouldResume(endedID: String, isPlaying: Bool, trackID current: String?) -> Bool {
        guard endedID == meetingID, !isPlaying else { return false }
        if let trackID, let current { return trackID == current }
        return true
    }
}
