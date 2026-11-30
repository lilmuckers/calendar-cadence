import Foundation

/// Which meetings get Cadence's attention: alerts, notifications, countdowns, "next" and the join
/// shortcut. One rule for both apps, so a meeting never alerts on one device and stays quiet on the
/// other.
///
/// A meeting is *quiet* when it is still on the agenda (if filters show it) but shouldn't interrupt:
/// you declined it, it was cancelled, or a clash choice muted it (`muted`, which also carries
/// agenda-only meetings where the caller has them).
public enum MeetingPolicy {
    public static func isQuiet(_ m: Meeting, muted: Set<String>) -> Bool {
        m.participation == .declined || m.isCanceled || muted.contains(m.id)
    }

    /// Ids of every quiet meeting in `meetings`.
    public static func quietIDs(in meetings: [Meeting], muted: Set<String>) -> Set<String> {
        muted.union(meetings.lazy.filter { $0.participation == .declined || $0.isCanceled }.map(\.id))
    }

    /// The next timed meeting that hasn't started and isn't quiet.
    public static func next(in meetings: [Meeting], now: Date, muted: Set<String>) -> Meeting? {
        meetings.first { !$0.isAllDay && $0.start > now && !isQuiet($0, muted: muted) }
    }

    /// Timed meetings in progress at `now` that aren't quiet.
    public static func current(in meetings: [Meeting], now: Date, muted: Set<String>) -> [Meeting] {
        meetings.filter { !$0.isAllDay && $0.isInProgress(at: now) && !isQuiet($0, muted: muted) }
    }
}
